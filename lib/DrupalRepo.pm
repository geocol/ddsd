package DrupalRepo;
use strict;
use warnings;
use Time::HiRes qw(time);
use JSON::PS;
use Promise;
use Promised::Flow;
use Web::URL;
use Web::URL::Encoding;
use Web::Encoding;
use Promised::File;
use Digest::SHA qw(sha256_hex);

use Repo;
push our @ISA, qw(Repo);

sub new_from_set_and_url ($$$;%) {
  my ($class, $set, $url, %args) = @_;

  my $self = bless {
    set => $set,
    url => $url,
  }, $class;

  my $u = $url->stringify;
  $u =~ s{#.*}{}s;
  $self->_set_key ($u);

  return $self;
} # new_from_set_and_url

sub type () { 'drupal' }

sub _abs_url ($$) {
  my ($self, $s) = @_;
  return undef unless defined $s and length $s;
  my $u = Web::URL->parse_string ($s, $self->{url});
  return $u; # or undef
} # _abs_url

sub _configured_url ($$) {
  my ($self, $key) = @_;
  return $self->_abs_url ($self->{$key});
} # _configured_url

sub _read_data_json ($$) {
  my ($self, $path) = @_;
  my $file = Promised::File->new_from_path ($path);
  return $file->read_byte_string->then (sub {
    return json_bytes2perl $_[0];
  }, sub {
    return undef;
  });
} # _read_data_json

sub _read_item_json ($$$) {
  my ($self, $in, $item) = @_;
  return Promise->resolve (undef)
      unless defined $item and defined $item->{files}->{data};
  return $self->_read_data_json
      ($self->storage->{path}->child ($item->{files}->{data}));
} # _read_item_json

sub _filename_from_iiif_image_url ($$) {
  my ($self, $url) = @_;
  return undef unless defined $url and length $url;
  # IIIF Image API: .../{identifier}/full/{size}/.../{quality}.{format}
  if ($url =~ m{/([^/]+)/full/[^/]+/[^/]+/[^/]+\.[A-Za-z0-9]+(?:\?.*)?\z}) {
    my $name = percent_decode_c $1;
    ## Drop directory names, otherwise the entrie name is to be
    ## ignored by |Repo.pm|.
    $name =~ s{/}{_}g;
    ## In many cases image type file extensions (e.g. .tiff, .jp2) are
    ## irrelevant to the wire image format.
    $name =~ s/\.(?:[Tt][Ii][Ff][Ff]?|[Jj][Pp]2)\z/\.jpeg/;
    return $name if defined $name and length $name;
  }
  return undef;
} # _filename_from_iiif_image_url

sub _image_urls_from_manifest ($$) {
  my ($self, $manifest) = @_;
  my @out;
  return \@out unless defined $manifest and ref $manifest eq 'HASH';

  my $push = sub {
    my ($url, $label) = @_;
    return unless defined $url and length $url;
    push @out, {url => $url, label => $label};
  };

  ## IIIF Presentation v2
  if (defined $manifest->{sequences} and ref $manifest->{sequences} eq 'ARRAY') {
    for my $seq (@{$manifest->{sequences}}) {
      next unless defined $seq and ref $seq eq 'HASH';
      my $canvases = $seq->{canvases};
      next unless defined $canvases and ref $canvases eq 'ARRAY';
      for my $canvas (@$canvases) {
        next unless defined $canvas and ref $canvas eq 'HASH';
        my $label = $canvas->{label};
        $label = $label->{''} if defined $label and ref $label eq 'HASH';
        my $images = $canvas->{images};
        next unless defined $images and ref $images eq 'ARRAY';
        for my $img (@$images) {
          next unless defined $img and ref $img eq 'HASH';
          my $res = $img->{resource};
          next unless defined $res and ref $res eq 'HASH';
          my $service = $res->{service};
          $service = $service->[0] if ref $service eq 'ARRAY';
          my $sid = (defined $service and ref $service eq 'HASH')
              ? ($service->{'@id'} // $service->{id}) : undef;
          if (defined $sid and length $sid) {
            $sid =~ s{/\z}{};
            $push->($sid . '/full/max/0/default.jpg', $label);
          } elsif (defined $res->{'@id'}) {
            $push->($res->{'@id'}, $label);
          } elsif (defined $res->{id}) {
            $push->($res->{id}, $label);
          }
        }
      }
    }
    return \@out;
  }

  ## IIIF Presentation v3
  if (defined $manifest->{items} and ref $manifest->{items} eq 'ARRAY') {
    for my $canvas (@{$manifest->{items}}) {
      next unless defined $canvas and ref $canvas eq 'HASH';
      my $label;
      if (defined $canvas->{label} and ref $canvas->{label} eq 'HASH') {
        for my $v (values %{$canvas->{label}}) {
          if (ref $v eq 'ARRAY' and @$v) { $label = $v->[0]; last; }
          if (not ref $v) { $label = $v; last; }
        }
      }
      my $pages = $canvas->{items};
      next unless defined $pages and ref $pages eq 'ARRAY';
      for my $page (@$pages) {
        next unless defined $page and ref $page eq 'HASH';
        my $annos = $page->{items};
        next unless defined $annos and ref $annos eq 'ARRAY';
        for my $anno (@$annos) {
          next unless defined $anno and ref $anno eq 'HASH';
          my $body = $anno->{body};
          $body = $body->[0] if ref $body eq 'ARRAY';
          next unless defined $body and ref $body eq 'HASH';
          my $service = $body->{service};
          $service = $service->[0] if ref $service eq 'ARRAY';
          my $sid = (defined $service and ref $service eq 'HASH')
              ? ($service->{id} // $service->{'@id'}) : undef;
          if (defined $sid and length $sid) {
            $sid =~ s{/\z}{};
            $push->($sid . '/full/max/0/default.jpg', $label);
          } elsif (defined $body->{id}) {
            $push->($body->{id}, $label);
          } elsif (defined $body->{'@id'}) {
            $push->($body->{'@id'}, $label);
          }
        }
      }
    }
  }

  return \@out;
} # _image_urls_from_manifest

sub _is_template_url ($$) {
  my ($self, $url) = @_;
  return 0 unless defined $url;
  return 1 if $url =~ m<\[paragraph:>;
  return 0;
} # _is_template_url

sub _image_file_entries ($$) {
  my ($self, $manifest) = @_;
  my $out = [];
  my $i = 0;
  for my $img (@{$self->_image_urls_from_manifest ($manifest)}) {
    $i++;
    my $key = sprintf 'image:%d', $i;
    my $raw = $img->{url};
    my $entry = {
      key => $key,
      raw_url => $raw,
      label => $img->{label},
    };
    if ($self->_is_template_url ($raw)) {
      $entry->{template} = 1;
    } else {
      my $u = $self->_abs_url ($raw);
      if (defined $u and $u->is_http_s) {
        $entry->{url} = $u;
        $entry->{file_name} = $self->_filename_from_iiif_image_url
            ($u->stringify) // sprintf ('image-%d.jpeg', $i);
      } else {
        $entry->{bad_url} = 1;
      }
    }
    push @$out, $entry;
  }
  return $out;
} # _image_file_entries

sub _discover_from_html ($$) {
  my ($self, $bytes) = @_;
  my $r = {};
  return $r unless defined $bytes and length $bytes;

  # <link rel="manifest" href="..."> / IIIF manifest link
  while ($bytes =~ m{<[Ll][Ii][Nn][Kk]\b([^>]+)>}gs) {
    my $attrs = $1;
    my ($rel) = $attrs =~ m{\b[Rr][Ee][Ll][\x09\x0A\x0D\x20]*=[\x09\x0A\x0D\x20]*["']?([^"'\s>]+)};
    my ($href) = $attrs =~ m{\b[Hh][Rr][Ee][Ff][\x09\x0A\x0D\x20]*=[\x09\x0A\x0D\x20]*["']([^"']+)};
    next unless defined $href;
    if (defined $rel and lc $rel eq 'manifest') {
      $r->{manifest_url} //= $self->_abs_url ($href);
    }
  }

  # <a ... href="...manifest.json"> (IIIF manifest link)
  while ($bytes =~ m{<a\b([^>]+)>(.*?)</a>}gs) {
    my $attrs = $1;
    my $text = $2;
    my ($href) = $attrs =~ m{\bhref\s*=\s*["']([^"']+)};
    next unless defined $href;
    my $u = $self->_abs_url ($href);
    next unless defined $u;
    if ($href =~ /manifest\.json(?:[?#].*)?\z/ or $text =~ /manifest/) {
      $r->{manifest_url} //= $u if $href =~ /manifest/;
    }
    # Metadata JSON export (site-specific pattern, e.g. /db_books/export/json/NNN)
    if ($href =~ m{/export/json/} or $text =~ /^\s*JSON\s*$/) {
      $r->{metadata_url} //= $u if $href =~ /json/i;
    }
  }

  # Generic IIIF manifest URL in attributes/text
  if (not defined $r->{manifest_url} and
      $bytes =~ m{(["'])(https?://[^"']*manifest[^"']*?)\1}) {
    my $u = $self->_abs_url ($2);
    $r->{manifest_url} = $u if defined $u;
  }

  # Drupal settings JSON blob (heuristic)
  if ($bytes =~ m{<script[^>]*data-drupal-selector="drupal-settings-json"[^>]*>(.*?)</script>}s) {
    my $json = json_bytes2perl $1;
    if (defined $json and ref $json eq 'HASH') {
      # Site-specific keys may vary; keep as extension point.
      $r->{drupal_settings} = $json;
    }
  }

  return $r;
} # _discover_from_html

sub fetch ($;%) {
  my ($self, %args) = @_;
  my $logger = $args{logger} // $self->set->app->logger;
  my $file_defs = $args{file_defs} || {};
  my $ret = {};
  my $as;
  my $page_item_key;
  my $referer = $args{referer} //
      Web::URL->parse_string (q</>, $self->{url})->stringify;

  ## 1. HTML page (discovery source / record)
  return $self->_fetch_file (
    $self->{url}, $file_defs->{'meta:page.html'},
    %args,
    mime => 'html',
    dest_type => 'meta',
    set_repo_type => 1,
    skip_if_found => $args{no_update},
    referer => $referer,
    logger => $logger,
  )->then (sub {
    my $r = $_[0];
    $page_item_key = $r->{key};
    $ret->{insecure} = 1 if $r->{insecure};
    if ($r->{error}) {
      $args{has_error}->() if $args{has_error};
      $logger->count (['fetch_failure']);
      $ret->{broken} = 1;
      if ($args{requires_package}) {
        return $logger->throw ({
          type => 'no Drupal package available',
          url => $self->{url}->stringify,
        });
      }
      return undef;
    }
    $ret->{has_package} = 1;
    return 1;
  })->then (sub {
    return undef unless $_[0];

    ## 2. Metadata JSON and IIIF manifest
    return $self->get_item_list (
      file_defs => $file_defs,
      has_error => $args{has_error},
      skip_other_files => $args{skip_other_files},
      with_source_meta => 1,
      with_item_key => 1,
      data_area_key => $args{data_area_key},
    )->then (sub {
      my $all_files = shift;
      my $files = [grep { $_->{type} eq 'meta' and $_->{key} ne 'meta:page.html' } @$all_files];
      $as = $logger->start (0+@$files, {
        type => 'pull drupal meta files',
        all_count => 0+@$all_files,
        selected_count => 0+@$files,
      });
      return promised_for {
        my $file = shift;
        $as->{next}->(undef, undef, {key => $file->{key}});

        my $u = $file->{source}->{url};
        unless (defined $u) {
          $args{has_error}->() if $args{has_error};
          $as->message ({
            type => 'broken file', format => 'Drupal metadata',
            key => 'url',
            file => $file,
          });
          return;
        }
        my $url = Web::URL->parse_string ($u);
        if (not defined $url or not $url->is_http_s) {
          $args{has_error}->() if $args{has_error};
          $as->message ({
            type => 'bad URL', format => 'Drupal metadata',
            value => $u, key => 'url', file => $file,
          });
          return;
        }

        return $self->_fetch_file (
          $url, $file_defs->{$file->{key}},
          %args,
          dest_type => 'meta',
          index_seen => 1, rev => $file->{rev}, item_key => $file->{item_key},
          skip_if_found => $args{no_update},
          referer => $referer,
          logger => $as,
        )->then (sub {
          my $r = $_[0];
          $ret->{insecure} = 1 if $r->{insecure};
          if ($r->{error}) {
            $args{has_error}->() if $args{has_error};
            $ret->{broken} = 1;
            $as->count (['fetch_failure']);
          }
        });
      } $files;
    })->then ($as->{ok}, $as->{ng});
  })->then (sub {
    return undef unless $ret->{has_package};

    ## 3. Images expanded from the manifest
    return $self->get_item_list (
      file_defs => $file_defs,
      has_error => $args{has_error},
      skip_other_files => $args{skip_other_files},
      with_source_meta => 1,
      with_item_key => 1,
      data_area_key => $args{data_area_key},
    )->then (sub {
      my $all_files = shift;
      my $files = [grep { $_->{type} eq 'file' } @$all_files];

      if (defined $args{only}) {
        my $only = $args{only};
        $files = [grep { $_->{key} eq $only } @$files];
      }
      if ($args{min}) {
        my $count = 0; # no image is fetched
        my @selected;
        for my $file (@$files) {
          if (--$count < 0) {
            $logger->count (['add_skipped']);
            next;
          }
          push @selected, $file;
        }
        $files = \@selected;
      }

      $as = $logger->start (0+@$files, {
        type => 'pull IIIF image files',
        all_count => 0+@$all_files,
        selected_count => 0+@$files,
      });
      return promised_for {
        my $file = shift;
        $as->{next}->(undef, undef, {key => $file->{key}});

        my $u = $file->{source}->{url};
        unless (defined $u) {
          $args{has_error}->() if $args{has_error};
          $as->message ({
            type => 'broken file', format => 'IIIF image',
            key => 'url',
            file => $file,
          });
          return;
        }
        my $url = Web::URL->parse_string ($u);
        if (not defined $url or not $url->is_http_s) {
          $args{has_error}->() if $args{has_error};
          $as->message ({
            type => 'bad URL', format => 'IIIF image',
            value => $u, key => 'url', file => $file,
          });
          return;
        }

        return $self->_fetch_file (
          $url, $file_defs->{$file->{key}},
          %args,
          index_seen => 1, rev => $file->{rev}, item_key => $file->{item_key},
          skip_if_found => $args{no_update},
          referer => $referer,
          logger => $as,
        )->then (sub {
          my $r = $_[0];
          $ret->{insecure} = 1 if $r->{insecure};
          if ($r->{error}) {
            $args{has_error}->() if $args{has_error};
            $ret->{broken} = 1;
            $as->count (['fetch_failure']);
          }
        });
      } $files;
    })->then ($as->{ok}, $as->{ng});
  })->then (sub {
    return $ret unless defined $page_item_key;
    return $self->_fetch_post_legal (
      %args,
      dest_item_key => $page_item_key,
      site_legal_key_url => $self->{url},
      logger => $logger,
    )->then (sub {
      return $ret;
    });
  });
} # fetch

sub get_item_list ($;%) {
  my ($self, %args) = @_;
  my $logger = $self->set->app->logger;
  my $file_defs = $args{file_defs} || {};
  my $files = [];

  my $pack_file = {
    type => 'package',
    key => 'package',
    package_item => {
      title => '', desc => '', author => '', org => '',
      lang => '',
      dir => 'auto',
      writing_mode => 'horizontal-tb',
      page_url => $self->{url}->stringify,
    },
  };

  my $in_path;
  my $in;
  my $log_bytes;

  my $add_file = sub {
    my (%opt) = @_;
    my $file_key = $opt{key};
    my $fdef = $file_defs->{$file_key};

    if ($args{skip_other_files} and
        $file_key ne 'meta:page.html' and
        not defined $fdef) {
      $logger->info ({
        type => 'item ignored by skip_other_files',
        value => $file_key,
      });
      return undef;
    }

    my $file = {key => $file_key, type => $opt{type} // 'file'};
    my $skipped;
    if (defined $fdef and $fdef->{skip}) {
      $skipped = 1;
      unless ($args{with_skipped}) {
        $logger->info ({
          type => 'item ignored by skip',
          value => $file_key,
          path => $in_path,
        });
        return undef;
      }
    }
    my $url = $opt{url};
    $file->{source}->{url} = $url->stringify
        if defined $url and $args{with_source_meta};
    my $item = $self->_set_item_file_info
        ([url_string => (defined $url ? $url->stringify : $opt{url_string})],
         $fdef, $in, $file, %args,
         skipped => $skipped,
         compute_mime => ($file->{type} ne 'package'),
         (defined $opt{default_mime} ? (default_mime => $opt{default_mime}) : ()),
         (defined $opt{default_file_name} ? (default_file_name => $opt{default_file_name}) : ()),
         (defined $opt{default_directory_name} ? (default_directory_name => $opt{default_directory_name}) : ()));
    if (defined $file->{package_item}->{file_time}) {
      $pack_file->{package_item}->{file_time} //= $file->{package_item}->{file_time};
      $pack_file->{package_item}->{file_time} = $file->{package_item}->{file_time}
          if $pack_file->{package_item}->{file_time} < $file->{package_item}->{file_time};
    }
    push @$files, $file;
    return $item;
  }; # $add_file

  return $self->read_index->then (sub {
    $in = $_[0];
    $in_path = $in->path->absolute;

    my $metadata_url;
    my $manifest_url;

    # Page HTML (source/meta record)
    my $page_item = $add_file->(key => 'meta:page.html', type => 'meta',
                                url => $self->{url},
                                default_mime => 'text/html;charset=utf-8',
                                default_directory_name => 'package',
                                default_file_name => 'page.html');
    if (not defined $page_item) {
      $logger->message ({
        type => 'no local copy available',
        url => $self->{url}->stringify,
        key => 'meta:page.html',
      });
      $args{has_error}->('no_local_copy') if $args{has_error};
    }

    my $page_file = $files->[-1]
        if @$files and $files->[-1]->{key} eq 'meta:page.html';

    ## Read the saved page HTML (discovery and legal sniffing) and its
    ## fetch log (legal metadata).
    my $page_bytes_p = Promise->resolve (undef);
    if (defined $page_item and defined $page_item->{files}->{data}) {
      $page_bytes_p = Promised::File->new_from_path
          ($self->storage->{path}->child ($page_item->{files}->{data}))
          ->read_byte_string;
    }
    my $log_bytes_p = Promise->resolve (undef);
    if (defined $page_item and defined $page_item->{files}->{log}) {
      $log_bytes_p = Promised::File->new_from_path
          ($self->storage->{path}->child ($page_item->{files}->{log}))
          ->read_byte_string;
    }

    return Promise->all ([$page_bytes_p, $log_bytes_p])->then (sub {
      my ($page_bytes, $lb) = @{$_[0]};
      $log_bytes = $lb;

      ## Discover from saved page HTML when URLs are not configured.
      if (defined $page_bytes and
          (not defined $metadata_url or not defined $manifest_url)) {
        my $d = $self->_discover_from_html ($page_bytes);
        $metadata_url //= $d->{metadata_url};
        $manifest_url //= $d->{manifest_url};
      }

      ## Legal: sniff the terms URL from the saved page HTML.
      if (defined $page_bytes and defined $page_file and
          ($args{with_props} or $args{requires_legal})) {
        my $terms_url = $self->_sniff_terms_url_in_html
            ($page_bytes, $self->{url});
        if (defined $terms_url) {
          $page_file->{parsed}->{site_terms_url} = $terms_url;
        }
      }
      ## Metadata JSON
      my $meta_item;
      if (defined $metadata_url) {
        $meta_item = $add_file->(key => 'meta:drupal.json', type => 'meta',
                                 url => $metadata_url,
                                 default_mime => 'application/json',
                                 default_directory_name => 'package',
                                 default_file_name => 'drupal.json');
      } else {
        $logger->info ({
          type => 'drupal metadata url not found',
          url => $self->{url}->stringify,
        });
      }

      ## IIIF manifest
      my $manifest_item;
      if (defined $manifest_url) {
        $manifest_item = $add_file->(key => 'meta:manifest.json', type => 'meta',
                                     url => $manifest_url,
                                     default_mime => 'application/json',
                                     default_directory_name => 'package',
                                     default_file_name => 'manifest.json');
      } else {
        $logger->message ({
          type => 'drupal manifest url not found',
          url => $self->{url}->stringify,
        });
      }

      ## Package title, when available.
      my $title_p = Promise->resolve (undef);
      if ($args{with_props} and defined $meta_item) {
        $title_p = $self->_read_item_json ($in, $meta_item)->then (sub {
          my $json = $_[0];
          my $title;
          if (defined $json and ref $json eq 'HASH') {
            $title = $json->{title};
          } elsif (defined $json and ref $json eq 'ARRAY') {
            for my $x (@$json) {
              if (defined $x and ref $x eq 'HASH' and defined $x->{title}) {
                $title = $x->{title};
                last;
              }
            }
          }
          if (defined $title and not ref $title and length $title) {
            $pack_file->{package_item}->{title} = $title;
          }
          return undef;
        });
      }

      return $title_p->then (sub {
        return undef unless defined $manifest_item;
        return $self->_read_item_json ($in, $manifest_item)->then (sub {
          my $manifest = $_[0];
          return undef unless defined $manifest;
          for my $entry (@{$self->_image_file_entries ($manifest)}) {
            if ($entry->{template}) {
              $logger->info ({
                type => 'URL template skipped',
                value => $entry->{raw_url},
              });
              next;
            }
            if (not defined $entry->{url}) {
              $logger->info ({
                type => 'bad URL',
                value => $entry->{raw_url},
                key => $entry->{key},
              });
              next;
            }
            $add_file->(key => $entry->{key}, type => 'file',
                        url => $entry->{url},
                        default_file_name => $entry->{file_name});
          }
          return undef;
        });
      });
    });
  })->then (sub {
    if ($args{with_props} or $args{with_snapshot_hash} or
        $args{requires_legal}) {
      unshift @$files, $pack_file
          unless @$files and $files->[0]->{type} eq 'package';
      if ($args{with_props} or $args{requires_legal}) {
        $pack_file->{package_item}->{legal} = [];
        if (defined $log_bytes) {
          $self->_parse_log_legal
              ($log_bytes => $pack_file->{package_item}->{legal});
        }
      }
      if ($args{with_snapshot_hash}) {
        $self->_set_snapshot_hash ($files);
      }
      $pack_file->{package_item}->{file_time} //= time;
    }
    return $files;
  });
} # get_item_list

sub _get_item ($$$) {
  my ($self, $ix, $args) = @_;
  if (defined $args->{url}) {
    my (undef, $item) = $ix->get_item
        (url_string => $args->{url}->stringify, file_def => undef);
    return $item;
  }
  return undef;
} # _get_item

1;

=head1 LICENSE

Copyright 2026 Wakaba <wakaba@suikawiki.org>.

This library is free software; you can redistribute it and/or modify
it under the same terms as Perl itself.

=cut

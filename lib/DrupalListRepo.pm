package DrupalListRepo;
use strict;
use warnings;
use Time::HiRes qw(time);
use Promise;
use Promised::Flow;
use Web::URL;
use Web::URL::Encoding;
use Web::Encoding;
use Promised::File;

use Repo;
push our @ISA, qw(Repo);

sub new_from_set_and_url ($$$;%) {
  my ($class, $set, $url, %args) = @_;

  my $self = bless {
    set => $set,
    url => $url,
  }, $class;

  $self->{base_url} = $self->_base_url;
  $self->_set_key ($self->{base_url}->stringify);

  return $self;
} # new_from_set_and_url

sub type () { 'drupallist' }

sub _base_url ($) {
  my ($self) = @_;
  my $url = $self->{url}->clone->no_fragment;
  my $query = $url->query;
  return $url unless defined $query and length $query;
  my %params;
  for my $pair (grep { length } split /&/, $query) {
    my ($key, $value) = split /=/, $pair, 2;
    $key = percent_decode_c ($key // '');
    $value = percent_decode_c ($value // '');
    $params{$key} = $value unless $key eq 'page';
  }
  if (%params) {
    $url->set_query_params (\%params);
  } else {
    $url = Web::URL->parse_string ($url->originpath);
  }
  return $url;
} # _base_url

sub _page_url ($$) {
  my ($self, $n) = @_;
  my $url = $self->{base_url}->clone;
  $url->set_query_params ({page => $n}, append => 1) if $n;
  return $url;
} # _page_url

sub _page_key ($$) {
  my ($self, $n) = @_;
  return "file:list:$n.html";
} # _page_key

sub _page_file_name ($$) {
  my ($self, $n) = @_;
  return "list-$n.html";
} # _page_file_name

sub _max_page_from_html ($$) {
  my ($self, $bytes) = @_;
  my $max = 0;
  return $max unless defined $bytes and length $bytes;
  while ($bytes =~ m{href=["'][^"']*[?&](?:amp;)?page=([0-9]+)}g) {
    $max = $1 if $max < $1;
  }
  return $max;
} # _max_page_from_html

sub fetch ($;%) {
  my ($self, %args) = @_;
  my $logger = $args{logger} // $self->set->app->logger;
  my $file_defs = $args{file_defs} || {};
  my $ret = {};
  my $as;
  my $page_item_key;
  my $referer = $args{referer} //
      Web::URL->parse_string (q</>, $self->{url})->stringify;

  ## 1. The first page, which also contains the pagination.
  return $self->_fetch_file (
    $self->_page_url (0), $file_defs->{$self->_page_key (0)},
    %args,
    mime => 'html',
    dest_type => 'file',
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
          type => 'no Drupal list package available',
          url => $self->{url}->stringify,
        });
      }
      return undef;
    }
    $ret->{has_package} = 1;
    return 1;
  })->then (sub {
    return undef unless $_[0];

    ## 2. All the pages listed by the pagination.
    return $self->get_item_list (
      file_defs => $file_defs,
      has_error => $args{has_error},
      skip_other_files => $args{skip_other_files},
      with_source_meta => 1,
      with_item_key => 1,
      data_area_key => $args{data_area_key},
    )->then (sub {
      my $all_files = shift;
      my $files = [grep {
        $_->{key} ne $self->_page_key (0)
      } @$all_files];
      if (defined $args{only}) {
        my $only = $args{only};
        $files = [grep { $_->{key} eq $only } @$files];
      }
      if ($args{skip_all}) {
        ## --min: only the first page (the source of the pagination)
        ## is fetched.  The other pages are fetched later by
        ## |use --all|.
        for my $file (@$files) {
          $logger->count (['add_skipped']);
        }
        $files = [];
      }
      $as = $logger->start (0+@$files, {
        type => 'pull Drupal list pages',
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
            type => 'broken file', format => 'Drupal list page',
            key => 'url',
            file => $file,
          });
          return;
        }
        my $url = Web::URL->parse_string ($u);
        if (not defined $url or not $url->is_http_s) {
          $args{has_error}->() if $args{has_error};
          $as->message ({
            type => 'bad URL', format => 'Drupal list page',
            value => $u, key => 'url', file => $file,
          });
          return;
        }

        return $self->_fetch_file (
          $url, $file_defs->{$file->{key}},
          %args,
          dest_type => 'file',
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
    return $ret if $self->{mirror_url};
    return $self->_fetch_post_legal (
      %args,
      dest_item_key => $page_item_key,
      site_legal_key_url => $self->{base_url},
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
      page_url => $self->{base_url}->stringify,
    },
  };

  my $in;
  my $log_bytes;
  my $page0_file;

  my $add_file = sub {
    my ($n) = @_;
    my $key = $self->_page_key ($n);
    my $fdef = $file_defs->{$key};
    my $file = {type => 'file', key => $key};
    my $skipped;
    if (defined $fdef and $fdef->{skip}) {
      $skipped = 1;
      unless ($args{with_skipped}) {
        $logger->info ({
          type => 'item ignored by skip',
          value => $key,
        });
        return undef;
      }
    }
    my $url = $self->_page_url ($n);
    $file->{source}->{url} = $url->stringify if $args{with_source_meta};
    my $item = $self->_set_item_file_info
        ([url_string => $url->stringify],
         $fdef, $in, $file, %args,
         skipped => $skipped,
         default_mime => 'text/html;charset=utf-8',
         default_file_name => $self->_page_file_name ($n));
    push @$files, $file;
    return $item;
  }; # $add_file

  return $self->read_index->then (sub {
    $in = $_[0];

    my $item0 = $add_file->(0);
    $page0_file = $files->[-1]
        if @$files and $files->[-1]->{key} eq $self->_page_key (0);
    my $bytes_p = Promise->resolve (undef);
    if (defined $item0 and defined $item0->{files}->{data}) {
      $bytes_p = Promised::File->new_from_path
          ($self->storage->{path}->child ($item0->{files}->{data}))
          ->read_byte_string;
    }
    my $log_p = Promise->resolve (undef);
    if (defined $item0 and defined $item0->{files}->{log}) {
      $log_p = Promised::File->new_from_path
          ($self->storage->{path}->child ($item0->{files}->{log}))
          ->read_byte_string;
    }
    return Promise->all ([$bytes_p, $log_p]);
  })->then (sub {
    my ($bytes0, $lb) = @{$_[0]};
    $log_bytes = $lb;

    my $pi = $pack_file->{package_item};
    my $max = 0;
    if (defined $bytes0 and defined $page0_file and
        ($args{with_props} or $args{requires_legal})) {
      my $terms_url = $self->_sniff_terms_url_in_html
          ($bytes0, $self->{base_url});
      if (defined $terms_url) {
        $page0_file->{parsed}->{site_terms_url} = $terms_url;
      }
    }
    if (defined $bytes0) {
      $max = $self->_max_page_from_html ($bytes0);
      while ($bytes0 =~ m{<h1\b[^>]*>(.*?)</h1>}gs) {
        my $title = $1;
        $title =~ s{<[^>]*>}{ }g;
        $title =~ s{&amp;}{&}g;
        $title =~ s{[\x09\x0A\x0D\x20]+}{ }g;
        $title =~ s{\A[\x09\x0A\x0D\x20]+}{};
        $title =~ s{[\x09\x0A\x0D\x20]+\z}{};
        $title = decode_web_utf8 $title;
        if (length $title) {
          $pi->{title} = $title;
          last;
        }
      }
      if (not length $pi->{title} and
          $bytes0 =~ m{<title>([^<]*)</title>}) {
        $pi->{title} = decode_web_utf8 $1;
      }
      if ($bytes0 =~ m{<html\b[^>]*\blang[\x09\x0A\x0D\x20]*=[\x09\x0A\x0D\x20]*["']([^"']+)["']}) {
        $pi->{lang} = $1;
      }
    }

    for my $n (1..$max) {
      $add_file->($n);
    }
    return undef;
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

1;

=head1 LICENSE

Copyright 2026 Wakaba <wakaba@suikawiki.org>.

This library is free software; you can redistribute it and/or modify
it under the same terms as Perl itself.

=cut

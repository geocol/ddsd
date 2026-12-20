package RepoListRepo;
use strict;
use warnings;
use Time::HiRes qw(time);
use Digest::SHA qw(sha256_hex);
use JSON::PS;
use Promise;
use Promised::Flow;
use Promised::File;
use Web::URL;

use Repo;
push our @ISA, qw(Repo);

sub new_from_upstream ($$$;%) {
  my ($class, $upstream_repo, $upstream_args, %args) = @_;

  my $self = bless {
    set => $upstream_repo->set,
    upstream_repo => $upstream_repo,
    upstream_args => $upstream_args || {},
  }, $class;
  $self->_set_key (join $;, 'repolist',
                   join $;, @{$upstream_repo->{key} || []});

  return $self;
} # new_from_upstream

sub type ($) { 'repolist' }

sub file_key () { 'file' }
sub file_name () { 'package_list.json' }

sub _page_source_url ($$) {
  my ($self, $file) = @_;
  return $file->{source}->{url}
      if defined $file->{source} and defined $file->{source}->{url};
  my $url = $self->{upstream_repo}->{base_url};
  return defined $url ? $url->stringify : undef;
} # _page_source_url

sub _repo_urls_from_html ($$$) {
  my ($self, $bytes, $base_url) = @_;
  my @out;
  my %seen;
  return \@out unless defined $bytes and defined $base_url;

  my $base_path = $base_url->path;
  $base_path =~ s{/\z}{};

  while ($bytes =~ m{<a\b([^>]*)>}gs) {
    my $attrs = $1;
    next unless $attrs =~ m{\bhref[\x09\x0A\x0D\x20]*=[\x09\x0A\x0D\x20]*["']([^"']+)["']};
    my $href = $1;
    $href =~ s{&amp;}{&}g;
    my $url = Web::URL->parse_string ($href, $base_url);
    next unless defined $url and $url->is_http_s;
    next unless $url->host->to_ascii eq $base_url->host->to_ascii;
    my $path = $url->path;
    $path =~ s{/\z}{};
    next unless $path =~ m{\A\Q$base_path\E/([^/]+)\z};
    my $id = $1;
    next unless length $id;
    my $repo_url = $url->originpath;
    next if $seen{$repo_url}++;
    push @out, $repo_url;
  }

  return \@out;
} # _repo_urls_from_html

sub _upstream_signature ($$) {
  my ($self, $upfiles) = @_;
  my @items = grep {
    defined $_->{key} and
        $_->{key} =~ m{\Afile:list:[0-9]+\.html\z}
  } @$upfiles;
  return sha256_hex join "\x0A",
      map { $_->{key} . "\x09" . ($_->{rev}->{sha256} // '') }
      sort { $a->{key} cmp $b->{key} } @items;
} # _upstream_signature

sub _file_from_item ($$%) {
  my ($self, $item, %args) = @_;
  return undef unless defined $item;
  my $file = {
    type => 'file',
    key => $self->file_key,
    rev => $item->{rev},
    package_item => {
      title => '',
      mime => 'application/json',
      file_name => $item->{file_name} // $self->file_name,
    },
    file => {
      directory => 'files',
      name => $item->{file_name} // $self->file_name,
    },
  };
  if ($args{with_path}) {
    $file->{path} = $self->storage->{path}->child ($item->{files}->{data});
  }
  if ($args{with_item_key}) {
    $file->{item_key} = $self->file_key;
  }
  return $file;
} # _file_from_item

sub _add_package ($$%) {
  my ($self, $files, %args) = @_;
  return $files unless $args{with_props} or $args{with_snapshot_hash} or
      $args{requires_legal};
  my $pack_file = {
    type => 'package',
    key => 'package',
    package_item => {
      title => '', desc => '', author => '', org => '',
      lang => '',
      dir => 'auto',
      writing_mode => 'horizontal-tb',
      page_url => (defined $self->{upstream_repo}->{base_url}
                   ? $self->{upstream_repo}->{base_url}->stringify : ''),
    },
  };
  if ($args{with_props} or $args{requires_legal}) {
    $pack_file->{package_item}->{legal} = [];
  }
  unshift @$files, $pack_file;
  $self->_set_snapshot_hash ($files) if $args{with_snapshot_hash};
  return $files;
} # _add_package

sub fetch ($;%) {
  my ($self, %args) = @_;

  my $uargs = {
    %args,
    skip_other_files => 0,
  };

  my $ret = {};
  return $self->{upstream_repo}->fetch (%$uargs)->then (sub {
    my $uret = $_[0] || {};
    if (exists $uret->{has_package}) {
      $ret->{has_package} = $uret->{has_package};
    } elsif (!$uret->{broken}) {
      $ret->{has_package} = 1;
    }
    $ret->{broken} = 1 if $uret->{broken};
    $ret->{insecure} = 1 if $uret->{insecure};
    return $ret;
  });
} # fetch

sub get_item_list ($;%) {
  my ($self, %args) = @_;
  my $file_key = $self->file_key;
  my $up = $self->{upstream_repo};

  return $up->get_item_list (
    with_path => 1,
    with_props => 1,
    with_source_meta => 1,
    with_item_key => 1,
    with_skipped => 1,
    skip_other_files => 0,
    has_error => $args{has_error},
  )->then (sub {
    my $upfiles = shift;
    my $signature = $self->_upstream_signature ($upfiles);

    return $self->read_index->then (sub {
      my $ix = $_[0];
      my $item = $ix->{json}->{items}->{$file_key};
      if (defined $item and not $args{force_generate} and
          ($item->{upstream_signature} // '') eq $signature) {
        return $ix->close->then (sub {
          return $self->_add_package
              ([$self->_file_from_item ($item, %args)], %args);
        });
      }
      return $ix->close->then (sub {
        return $self->_generate ($upfiles, $signature, \%args)->then (sub {
          return $self->_add_package ($_[0], %args);
        });
      });
    });
  });
} # get_item_list

sub _generate ($$$$) {
  my ($self, $upfiles, $signature, $args) = @_;
  my $file_key = $self->file_key;

  my @pages;
  if ($self->{upstream_repo}->type eq 'drupallist') {
    @pages = grep {
      defined $_->{key} and
          $_->{key} =~ m{\Afile:list:[0-9]+\.html\z} and
          defined $_->{path}
    } @$upfiles;
  }

  my @urls;
  my %seen;
  return (promised_for {
    my $page = shift;
    my $base_url = Web::URL->parse_string
        ($self->_page_source_url ($page) // '');
    return unless defined $base_url;
    return Promised::File->new_from_path ($page->{path})->read_byte_string
        ->then (sub {
      for my $url (@{$self->_repo_urls_from_html ($_[0], $base_url)}) {
        next if $seen{$url}++;
        push @urls, $url;
      }
    });
  } \@pages)->then (sub {
    my $bytes = perl2json_bytes (\@urls);
    my $sha = sha256_hex $bytes;

    return $self->lock_index->then (sub {
      my $ix = $_[0];
      $ix->ensure_type ($self->type);
      my $item = $ix->{json}->{items}->{$file_key};
      if (defined $item and ($item->{rev}->{sha256} // '') eq $sha) {
        $item->{upstream_signature} = $signature;
        $ix->touch;
        return $ix->save->then (sub {
          return [$self->_file_from_item ($item, %$args)];
        })->finally (sub { $ix->close });
      }
      my $dpath = $ix->{storage}->create_child_path
          (dir_name => 'objects', ext => 'dat');
      my $rel = $dpath->relative ($ix->{storage}->{path});
      return Promised::File->new_from_path ($dpath)
          ->write_byte_string ($bytes)->then (sub {
        return Promised::File->new_from_path ($dpath)->chmod (0444);
      })->then (sub {
        my $new_item = {
          type => 'file',
          rev => {timestamp => time,
                  sha256 => $sha,
                  length => length $bytes},
          upstream_signature => $signature,
          file_name => $self->file_name,
          files => {data => $rel},
        };
        $ix->{json}->{items}->{$file_key} = $new_item;
        $ix->touch;
        return $ix->save->then (sub {
          return [$self->_file_from_item ($new_item, %$args)];
        })->finally (sub { $ix->close });
      });
    });
  });
} # _generate

1;

=head1 LICENSE

Copyright 2026 Wakaba <wakaba@suikawiki.org>.

This library is free software; you can redistribute it and/or modify
it under the same terms as Perl itself.

=cut

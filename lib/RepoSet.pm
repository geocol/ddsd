package RepoSet;
use strict;
use warnings;
use Web::URL;

use FSStorage;

sub new_from_app_and_path ($$$) {
  my ($class, $app, $path) = @_;

  my $self = bless {
    app => $app,
  }, $class;
  $self->{storage} = FSStorage->new_from_path ($path->absolute);

  return $self;
} # new_from_path

sub app ($) { $_[0]->{app} }
sub storage ($) { $_[0]->{storage} }

sub get_repo_by_source ($$%) {
  my ($self, $source, %args) = @_;
  my $logger = $self->app->logger;

  my $el = $args{error_location} || {path => $args{path}->absolute};
  
  my $type = $source->{type} // '';
  my $bad_method = $args{allow_bad_repo_type} ? 'message' : 'throw';
  if ($type eq 'ckan') {
    require CKANRepo;
    my $url = Web::URL->parse_string ($source->{url} // '');
    if (not defined $url or not $url->is_http_s) {
      $logger->$bad_method ({
        type => 'bad source url',
        value => $source->{url} // '',
        %$el,
      });
      return undef;
    }
    return CKANRepo->new_from_set_and_url ($self, $url);
  } elsif ($type eq 'ckansite') {
    require CKANSiteRepo;
    my $url = Web::URL->parse_string ($source->{url} // '');
    if (not defined $url or not $url->is_http_s) {
      $logger->$bad_method ({
        type => 'bad source url',
        value => $source->{url} // '',
        %$el,
      });
      return undef;
    }
    return CKANSiteRepo->new_from_set_and_url ($self, $url);
  } elsif ($type eq 'packref') {
    require PackRefRepo;
    my $url = Web::URL->parse_string ($source->{url} // '');
    if (not defined $url or not $url->is_http_s) {
      $logger->$bad_method ({
        type => 'bad source url',
        value => $source->{url} // '',
        %$el,
      });
      return undef;
    }
    return PackRefRepo->new_from_set_and_url ($self, $url);
  } elsif ($type eq 'single') {
    require SingleRepo;
    my $url = Web::URL->parse_string ($source->{url} // '');
    if (not defined $url or not $url->is_http_s) {
      $logger->$bad_method ({
        type => 'bad source url',
        value => $source->{url} // '',
        %$el,
      });
      return undef;
    }
    return SingleRepo->new_from_set_and_url ($self, $url);
  } elsif ($type eq 'dcatus') {
    require DcatusRepo;
    my $id = $source->{id} // '';
    unless (length $id) {
      $logger->$bad_method ({
        type => 'bad source',
        %$el,
        source => $source,
      });
      return undef;
    }
    if (defined $source->{source} and ref $source->{source} eq 'HASH') {
      my $upstream_repo = $self->get_repo_by_source ($source->{source}, %args);
      return undef unless defined $upstream_repo;
      my $upstream_url = Web::URL->parse_string ($source->{source}->{url} // '');
      if (defined $upstream_url) {
        return DcatusRepo->new_from_upstream
            ($upstream_repo, {url => $upstream_url}, id => $id);
      }
      $logger->$bad_method ({
        type => 'bad source',
        %$el,
        source => $source,
      });
      return undef;
    }
    $logger->$bad_method ({
      type => 'bad source',
      %$el,
      source => $source,
    });
    return undef;
  } elsif ($type eq 'filtered') {
    unless (defined $source->{source} and ref $source->{source} eq 'HASH') {
      $logger->$bad_method ({
        type => 'bad source',
        %$el,
        source => $source,
      });
      return undef;
    }
    my $upstream_repo = $self->get_repo_by_source ($source->{source}, %args);
    return undef unless defined $upstream_repo;
    require FilteredRepo;
    my $uargs = {};
    if (defined $source->{file_url}) {
      my $url = Web::URL->parse_string ($source->{file_url});
      if (not defined $url) {
        $logger->$bad_method ({
          type => 'bad source file_url',
          value => $source->{file_url} // '',
          %$el,
        });
        return undef;
      }
      $uargs->{url} = $url;
    } elsif (defined $source->{file_path}) {
      $uargs->{path_string} = $source->{file_path};
    }
    return FilteredRepo->new_from_upstream ($upstream_repo, $uargs,
      filter => $source->{filter},
      upstream_file_key => $source->{upstream_file_key},
    );
  } elsif ($type eq 'zip') {
    unless (defined $source->{source} and ref $source->{source} eq 'HASH') {
      $logger->$bad_method ({
        type => 'bad source',
        %$el,
        source => $source,
      });
      return undef;
    }
    my $upstream_repo = $self->get_repo_by_source ($source->{source}, %args);
    require ZipRepo;
    if (defined $source->{file_url}) {
      my $url = Web::URL->parse_string ($source->{file_url});
      if (not defined $url) {
        $logger->$bad_method ({
          type => 'bad source file_url',
          value => $source->{file_url} // '',
          %$el,
        });
        return undef;
      }
      return ZipRepo->new_from_upstream
          ($upstream_repo, {url => $url},
           forced_encoding => $source->{forced_encoding}, # or undef
           forced_tzoffset => $source->{forced_tzoffset}); # or undef
    } elsif (defined $source->{file_path}) {
      return ZipRepo->new_from_upstream
          ($upstream_repo, {path_string => $source->{file_path}},
           forced_encoding => $source->{forced_encoding}, # or undef
           forced_tzoffset => $source->{forced_tzoffset}); # or undef
    } else {
      $logger->$bad_method ({
        type => 'bad source',
        %$el,
        source => $source,
      });
      return undef;
    }
  } elsif ($type eq 'drupal') {
    require DrupalRepo;
    my $url = Web::URL->parse_string ($source->{url} // '');
    if (not defined $url or not $url->is_http_s) {
      $logger->$bad_method ({
        type => 'bad source url',
        value => $source->{url} // '',
        %$el,
      });
      return undef;
    }
    return DrupalRepo->new_from_set_and_url ($self, $url);
  } elsif ($type eq 'drupallist') {
    require DrupalListRepo;
    my $url = Web::URL->parse_string ($source->{url} // '');
    if (not defined $url or not $url->is_http_s) {
      $logger->$bad_method ({
        type => 'bad source url',
        value => $source->{url} // '',
        %$el,
      });
      return undef;
    }
    return DrupalListRepo->new_from_set_and_url ($self, $url);
  } elsif ($type eq 'repolist') {
    unless (defined $source->{source} and ref $source->{source} eq 'HASH') {
      $logger->$bad_method ({
        type => 'bad source',
        %$el,
        source => $source,
      });
      return undef;
    }
    my $upstream_repo = $self->get_repo_by_source ($source->{source}, %args);
    return undef unless defined $upstream_repo;
    require RepoListRepo;
    return RepoListRepo->new_from_upstream ($upstream_repo, {});
  } elsif ($type eq 'files' and $args{allow_files}) {
    return '';
  } else {
    $logger->$bad_method ({
      type => 'unknown repo type',
      value => $type,
      %$el,
    });
    return undef;
  }
} # get_repo_by_source

1;

=head1 LICENSE

Copyright 2024-2026 Wakaba <wakaba@suikawiki.org>.

This library is free software; you can redistribute it and/or modify
it under the same terms as Perl itself.

=cut

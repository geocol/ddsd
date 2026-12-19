package Command;
use strict;
use warnings;
use Promised::Flow;

sub new_from_app ($$) {
  return bless {app => $_[1]}, $_[0];
} # new_from_app

sub app ($) { $_[0]->{app} }
sub has_error ($;$) { if (@_ > 1) { $_[0]->{has_error} = $_[1] } $_[0]->{has_error} }
sub fatal_error ($;$) { if (@_ > 1) { $_[0]->{fatal_error} = $_[1] } $_[0]->{fatal_error} }

sub _pull_ddsd_data ($;%) {
  my ($self, %args) = @_;
  ## Tests can pre-seed ddsd data and skip the network update.
  return Promise->resolve if $ENV{TEST_SKIP_DDSD_DATA_UPDATE};
  my $logger = $self->app->logger;

  $logger->info ({
    type => 'update local ddsd data',
  });
  
  return promised_for {
    my ($key, $def) = @{$_[0]};

    my $repo = $self->app->repo_set->get_repo_by_source
        ($def, error_location => {});
    # no mirror
    return $repo->fetch (
      cacert => $args{cacert},
      insecure => $args{insecure} || $def->{insecure},
      file_defs => $def->{files},
      has_error => sub { $self->has_error (1) },
      skip_other_files => $def->{skip_other_files},
      is_special_repo => 1,
      data_area_key => undef,
    )->then (sub {
      my $ret = $_[0];
      unless ($ret->{has_package} or $ret->{not_modified}) {
        $logger->message ({
          type => 'package data not available',
          value => $key,
          source => $def,
        });
        return;
      }
      
      my $da_repo = $self->app->ddsd_data_area->get_repo ($key);
      if (not defined $da_repo) {
        $logger->message ({
          type => 'bad data area name',
          value => $key,
        });
        $self->has_error (1);
        return;
      }
      return $repo->construct_file_list (
        $def,
        has_error => sub { $self->has_error (1) },
        skip_other_files => $def->{skip_other_files},
        data_area_key => undef,
      )->then (sub {
        my $files = shift;
        return $da_repo->sync ($repo, $files, data_area_key => undef);
        ## |data_area_key| is intentionally left |undef|.  ddsd
        ## packages are not defined by |config/ddsd/packages.json| by
        ## definition.
      })->finally (sub {
        return $da_repo->close;
      });
    })->finally (sub {
      return $repo->close;
    });
  } [
    ['legal' => {
      type => 'packref',
      url => 'https://raw.githubusercontent.com/geocol/ddsd-data/master/legal/packref.json',
    }],
    ['mirrors' => {
      type => 'packref',
      url => 'https://raw.githubusercontent.com/geocol/ddsd-data/master/mirrors/packref.json',
    }],
  ];
} # _pull_ddsd_data

1;

=head1 LICENSE

Copyright 2024 Wakaba <wakaba@suikawiki.org>.

This library is free software; you can redistribute it and/or modify
it under the same terms as Perl itself.

=cut

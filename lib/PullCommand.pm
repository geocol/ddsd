package PullCommand;
use strict;
use warnings;
use Web::URL;
use JSON::PS;
use Promised::Flow;
use Promised::File;

use Command;
push our @ISA, qw(Command);

use FileNames;
use PackageListFile;

sub run ($;%) {
  my ($self, %args) = @_;
  my $logger = $self->app->logger;

  return $self->_pull_ddsd_data (%args)->then (sub {
    return PackageListFile->open_by_app ($self->app, allow_missing => 1);
  })->then (sub {
    my $plist = $_[0];
    my $list = $plist->defs;
    my $as = $logger->start (0+keys %$list, {
      type => 'pull packages',
    });
    return Promise->resolve->then (sub {
      my $found = {};
      return promised_for {
        my $key = shift;
        $as->{next}->(undef, undef, {key => $key});
        return if $key =~ /^\s*#/;

        if ($found->{FileNames::normalize_for_duplicate_check $key}++) {
          $as->message ({
            type => 'duplicate data package name',
            value => $key,
          });
          $self->has_error (1);
          return;
        }
        
        my $def = $list->{$key};
        my $pkg_has_error = 0;
        my $has_error = sub {
          $self->has_error (1);
          $pkg_has_error = 1;
        };

        my $repo = $self->app->repo_set->get_repo_by_source
            ($def, path => $plist->path);
        return $repo->_find_mirror ($key, $def)->then (sub {
          return $repo->fetch (
            cacert => $args{cacert},
            insecure => $args{insecure} || $def->{insecure},
            file_defs => $def->{files},
            has_error => $has_error,
            skip_other_files => $def->{skip_other_files},
            skip_if_new => $args{skip_if_new},
            data_area_key => $key,
            logger => $as,
          );
        })->then (sub {
          my $ret = $_[0];
          unless ($ret->{has_package}) {
            $as->message ({
              type => 'package data not available',
              value => $key,
              source => $def,
            });
            $self->has_error (1);
            return;
          }

          my $da_repo = $self->app->data_area->get_repo ($key);
          if (not defined $da_repo) {
            $as->message ({
              type => 'bad data area name',
              value => $key,
              path => $plist->path,
            });
            $self->has_error (1);
            return;
          }
          return $repo->construct_file_list (
            $def,
            has_error => $has_error,
            skip_other_files => $def->{skip_other_files},
            extract => 1,
            data_area_key => $key,
          )->then (sub {
            my $files = shift;
            my $has_snaps = grep {
              defined $_->{snapshot}->{file_name} or
              defined $_->{snapshot}->{dup_file_name}
            } @$files;
            if ($pkg_has_error and not $has_snaps and
                ($da_repo->storage->{path}->child ('index.json')->exists or
                 $da_repo->storage->{path}->child ('files')->exists)) {
              ## Nothing can be written and existing data would be
              ## lost by |sync|.
              return;
            }
            return $da_repo->sync ($repo, $files, data_area_key => $key);
          })->finally (sub {
            return $da_repo->close;
          });
        })->finally (sub {
          return $repo->close;
        });
      } [keys %$list];
    })->then ($as->{ok}, $as->{ng})->finally (sub {
      return $plist->close;
    });
  })->finally (sub {
    $logger->message_counts;
  });
} # run

1;

=head1 LICENSE

Copyright 2024-2025 Wakaba <wakaba@suikawiki.org>.

This library is free software; you can redistribute it and/or modify
it under the same terms as Perl itself.

=cut

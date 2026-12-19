use strict;
use warnings;
use Path::Tiny;
use lib glob path (__FILE__)->parent->parent->child ('t_deps/lib');
use Tests;

Test {
  my $current = shift;
  my $key = 'dcatus_missing_' . int(rand 1000000);
  my $ds_id = "https://www.arcgis.com/home/item.html?id=$key";
  my $feed_url = "https://hoge/api/feed/dcat-us/1.1.json?missing=$key";
  my $dist_url = "https://hoge/data/file1-$key.csv.zip";
  return $current->prepare (
    {
      $key => {
        type => 'dcatus',
        id => $ds_id,
        source => { type => 'single', url => $feed_url },
      },
    },
    {
      "https://hoge/documents/$key" => {
        text => qq{<html><head></head></html>},
      },
      $feed_url => {
        json => {
          dataset => [
            {
              identifier => $ds_id,
              landingPage => "https://hoge/documents/$key",
              title => 'Test Dataset',
              distribution => [
                { title => 'Data file', format => 'ZIP', mediaType => 'application/zip', accessURL => $dist_url },
              ],
            },
          ],
        },
      },
      $dist_url => {status => 404, text => "not found"},
    },
  )->then (sub {
    return $current->run ('pull');
  })->then (sub {
    my $r = $_[0];
    test { isnt $r->{exit_code}, 0 } $current->c;
    my $found;
    my $root = $current->app_path(0)->child('local/ddsd/repo/single');
    $root->visit(sub { $found = 1 if $_->basename eq 'index.json' }, {recurse => 1}) if $root->is_dir;
    test { ok $found, 'upstream index.json exists after fetch failure' } $current->c;
    return $current->run ('export', additional => ['mirrorzip', $key, 'foo.zip']);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 12;
    } $current->c;
    return $current->check_files ([
      {path => 'foo.zip', is_none => 1},
    ]);
  });
} n => 4, name => 'export fails when dcatus local copy is unavailable';

Run;

=head1 LICENSE

Copyright 2026 Wakaba <wakaba@suikawiki.org>.

This library is free software; you can redistribute it and/or modify
it under the same terms as Perl itself.

=cut

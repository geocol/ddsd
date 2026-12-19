use strict;
use warnings;
use Path::Tiny;
use lib glob path (__FILE__)->parent->parent->child ('t_deps/lib');
use Tests;

Test {
  my $current = shift;
  my $key = "pull_missing_" . rand;
  return $current->prepare ({
    hoge => {
      type => 'ckan',
      url => "https://hoge/dataset/$key",
    },
  }, {
    "https://hoge/dataset/$key" => { text => "x" },
    "https://hoge/dataset/activity/$key" => { text => "y" },
    "https://hoge/api/action/package_show?id=$key" => {
      text => qq{ {"success": true, "result": {"resources": [{"url": "https://hoge/$key/abc.txt"}]}} },
    },
    "https://hoge/$key/abc.txt" => { status => 404, text => "not found" },
  })->then (sub {
    return $current->run ('pull');
  })->then (sub {
    my $r = $_[0];
    test {
      isnt $r->{exit_code}, 0;
    } $current->c;
    my $found;
    my $root = $current->app_path(0)->child('local/ddsd/repo/ckan');
    $root->visit(sub { $found = 1 if $_->basename eq 'index.json' }, {recurse => 1}) if $root->is_dir;
    test { ok $found, 'ckan index.json exists after fetch failure' } $current->c;
  });
} n => 2, name => 'ckan keeps index when resource fetch fails';

Test {
  my $current = shift;
  my $key = "pull_missing_" . rand;
  return $current->prepare ({
    hoge => {
      type => 'ckan',
      url => "https://hoge/dataset/$key",
    },
  }, {
    "https://hoge/dataset/$key" => { text => "x" },
    "https://hoge/dataset/activity/$key" => { text => "y" },
    "https://hoge/api/action/package_show?id=$key" => { status => 404, text => "not found" },
  })->then (sub {
    return $current->run ('pull');
  })->then (sub {
    my $r = $_[0];
    test {
      isnt $r->{exit_code}, 0;
    } $current->c;
    my $found;
    my $root = $current->app_path(0)->child('local/ddsd/repo/ckan');
    $root->visit(sub { $found = 1 if $_->basename eq 'index.json' }, {recurse => 1}) if $root->is_dir;
    test { ok $found, 'ckan index.json exists after package_show fetch failure' } $current->c;
  });
} n => 2, name => 'ckan keeps index when package_show fetch fails';

Test {
  my $current = shift;
  my $key = 'pull_packref_' . rand;
  return $current->prepare (
    {
      $key => {
        type => 'packref',
        url => "https://hoge/$key/pack.json",
      },
    },
    {
      "https://hoge/$key/pack.json" => {
        json => {
          type => 'packref',
          source => { type => 'single', url => "https://hoge/$key/file.txt" },
        },
      },
      "https://hoge/$key/file.txt" => {status => 404, text => "not found"},
    },
  )->then (sub {
    return $current->run ('pull');
  })->then (sub {
    my $r = $_[0];
    test {
      isnt $r->{exit_code}, 0;
    } $current->c;
    my $found;
    my $root = $current->app_path(0)->child('local/ddsd/repo/packref');
    $root->visit(sub { $found = 1 if $_->basename eq 'index.json' }, {recurse => 1}) if $root->is_dir;
    test { ok $found, 'packref index.json exists after fetch failure' } $current->c;
  });
} n => 2, name => 'packref keeps index when content fetch fails';

Test {
  my $current = shift;
  my $key = 'pull_dcatus_' . int(rand 1000000);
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
    test {
      isnt $r->{exit_code}, 0;
    } $current->c;
    my $found;
    my $root = $current->app_path(0)->child('local/ddsd/repo/single');
    $root->visit(sub { $found = 1 if $_->basename eq 'index.json' }, {recurse => 1}) if $root->is_dir;
    test { ok $found, 'upstream index.json exists after dcatus dist fetch failure' } $current->c;
  });
} n => 2, name => 'dcatus keeps upstream index when dist fetch fails';

Run;

=head1 LICENSE

Copyright 2026 Wakaba <wakaba@suikawiki.org>.

This library is free software; you can redistribute it and/or modify
it under the same terms as Perl itself.

=cut

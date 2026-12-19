use strict;
use warnings;
use Path::Tiny;
use lib glob path (__FILE__)->parent->parent->child ('t_deps/lib');
use Tests;

Test {
  my $current = shift;
  my $key = '' . rand;
  my $dataset_url = "https://hoge/abc/dataset/$key";
  my $api_url = "https://hoge/abc/api/action/package_show?id=$key";
  my $activity_url = "https://hoge/abc/dataset/activity/$key";
  my $resource_url = "https://hoge/$key/r1";
  return $current->prepare (
    {
      foo => {
        type => 'ckan',
        url => $dataset_url,
      },
    },
    {
      $dataset_url => {
        text => q{<meta name="generator" content="ckan 1.2.3">},
      },
      $activity_url => {text => "activity"},
      $api_url => {
        json => {
          success => \1,
          result => {
            resources => [
              {id => 'r1', url => $resource_url},
            ],
          },
        },
      },
      $resource_url => {text => "r1"},
    },
  )->then (sub {
    return $current->run ('pull');
  })->then (sub {
    my $r = $_[0];
    test { is $r->{exit_code}, 0 } $current->c;
    ## Remove the local repository index so that the next pull cannot
    ## produce any snapshot file name.
    my $repo_path = $current->app_path (0)->child
        ($current->repo_path ('ckan', $dataset_url));
    if ($repo_path->is_dir) {
      system ('chmod', '-R', 'u+w', $repo_path->stringify);
      $repo_path->remove_tree;
    }
    return;
  })->then (sub {
    return $current->prepare (undef, {
      $dataset_url => {status => 404, text => ''},
      $activity_url => {status => 404, text => ''},
      $api_url => {status => 404, text => ''},
      $resource_url => {status => 404, text => ''},
    });
  })->then (sub {
    return $current->run ('pull');
  })->then (sub {
    my $r = $_[0];
    test { is $r->{exit_code}, 12 } $current->c;
    return $current->check_files ([
      {path => 'local/data/foo/index.json', json => sub {
        my $json = shift;
        is $json->{type}, 'datasnapshot';
        ok $json->{items}->{'file:id:r1'};
      }},
      {path => 'local/data/foo/files/r1', text => "r1"},
    ]);
  });
} n => 6, name => 'preserve data on pull error';

Run;

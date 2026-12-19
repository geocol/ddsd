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
      "https://hoge/abc/dataset/activity/$key" => {text => "activity"},
      $api_url => {
        json => {
          success => \1,
          result => {
            resources => [
              {id => 'r1', url => "https://hoge/$key/r1"},
            ],
          },
        },
      },
      "https://hoge/$key/r1" => {text => "r1"},
    },
  )->then (sub {
    return $current->run ('pull');
  })->then (sub {
    my $r = $_[0];
    test { is $r->{exit_code}, 0 } $current->c;

    my $path = $current->app_path (0)->child
        ($current->repo_path ('ckan', $dataset_url))->child ('index.json');
    my $json = json_bytes2perl $path->slurp;
    my $item_key = $json->{urls}->{$api_url};
    die "No item for $api_url" unless defined $item_key;
    ## Make the package metadata old enough to be fetched again, and
    ## make a resource file recent but broken.
    $json->{items}->{$item_key}->{rev}->{timestamp} = time - 30*24*60*60;
    for my $k (keys %{$json->{items}}) {
      my $item = $json->{items}->{$k};
      next unless $item->{type} eq 'file';
      $item->{rev}->{http_error} = 1;
      $item->{rev}->{timestamp} = time;
    }
    $path->spew (perl2json_bytes_for_record $json);
    return;
  })->then (sub {
    return $current->run ('pull', additional => ['--skip-if-new']);
  })->then (sub {
    my $r = $_[0];
    test { is $r->{exit_code}, 12 } $current->c;
  });
} n => 2, name => 'skip-if-new broken item';

Run;

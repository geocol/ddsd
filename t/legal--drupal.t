use strict;
use utf8;
use warnings;
use Path::Tiny;
BEGIN { $ENV{TEST_MAX_CONCUR} = 1 }
use lib glob path (__FILE__)->parent->parent->child ('t_deps/lib');
use Tests;
no_shared_ddsd_data;

sub drupal_page {
  my ($manifest_url, $meta_url, $extra) = @_;
  $extra //= '';
  return qq{<!DOCTYPE html><html><head>
<meta name="Generator" content="Drupal 11 (https://www.drupal.org)" />
</head><body>
<a href="$manifest_url">マニフェスト</a><a href="$meta_url">JSON</a>
$extra
</body></html>};
} # drupal_page

sub drupal_resources {
  my ($current, $book_id, $page_url, $manifest_url, $meta_url, $img1) = @_;
  return {
    $page_url => {
      text => drupal_page ($manifest_url, $meta_url),
    },
    $meta_url => {json => [{title => "T", id => $book_id}]},
    $manifest_url => {json => {
      '@context' => 'http://iiif.io/api/presentation/2/context.json',
      '@id' => $manifest_url, '@type' => 'sc:Manifest',
      sequences => [{ '@type' => 'sc:Sequence', canvases => [
        { '@id' => "c1", '@type' => 'sc:Canvas', images => [{ '@type' => 'oa:Annotation', motivation => 'sc:painting', resource => {
          '@id' => "r1", '@type' => 'dctypes:Image', format => 'image/jpeg',
          service => { '@id' => "https://hoge/iiif/2/$book_id%2F001.tif" },
        }}]},
      ]}],
    }},
    $img1 => {text => "IMG1", mime => 'image/jpeg'},
  };
} # drupal_resources

Test {
  my $current = shift;
  my $key = int(rand 100000000);
  my $book_id = "book" . $key;
  my $node_id = "10" . int(rand 10000);
  my $page_url = "https://hoge/books/$book_id";
  my $manifest_url = "https://hoge/iiif/books/$book_id/manifest.json";
  my $meta_url = "https://hoge/db_books/export/json/$node_id";
  my $img1 = "https://hoge/iiif/2/$book_id%2F001.tif/full/max/0/default.jpg";
  my $resources = drupal_resources
      ($current, $book_id, $page_url, $manifest_url, $meta_url, $img1);
  $resources->{$current->legal_url_prefix . 'websites.json'} = {
    json => [
      {
        url_prefix => "https://hoge/",
        source => {type => 'packref', url => "https://hoge/$key/license.json"},
        legal_key => "$key-license",
      },
    ],
  };
  $resources->{"https://hoge/$key/license.json"} = {
    json => {type => 'packref', source => {type => 'files'}},
  };
  return $current->prepare (
    { $book_id => {type => 'drupal', url => $page_url} },
    $resources,
  )->then (sub {
    return $current->run ('pull');
  })->then (sub {
    my $r = $_[0];
    test { is $r->{exit_code}, 0 } $current->c;
    return $current->run ('legal', additional => [$book_id, '--json'], jsonl => 1);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 0;
      my $item = $r->{jsonl}->[0];
      is 0+@{$item->{legal}}, 2;
      {
        my $l = $item->{legal}->[0];
        is $l->{type}, 'site_terms';
        is $l->{key}, "$key-license";
        is $l->{source_type}, 'site_legal';
        is $l->{source_url}, undef;
        is $l->{is_free}, 'unknown';
        ok 0+@{$l->{timestamps}};
      }
      {
        my $l = $item->{legal}->[1];
        is $l->{type}, 'disclaimer';
        is $l->{key}, '-ddsd-disclaimer';
        is $l->{source_type}, 'sniffer';
        is $l->{is_free}, 'unknown';
      }
      is $item->{is_free}, 'unknown';
      ok ! $item->{insecure};
    } $current->c;
  });
} n => 15, name => 'site legal';

Test {
  my $current = shift;
  my $key = int(rand 100000000);
  my $book_id = "book" . $key;
  my $node_id = "10" . int(rand 10000);
  my $page_url = "https://hoge/books/$book_id";
  my $manifest_url = "https://hoge/iiif/books/$book_id/manifest.json";
  my $meta_url = "https://hoge/db_books/export/json/$node_id";
  my $img1 = "https://hoge/iiif/2/$book_id%2F001.tif/full/max/0/default.jpg";
  my $terms_url = "https://hoge/terms-$key";
  my $resources = drupal_resources
      ($current, $book_id, $page_url, $manifest_url, $meta_url, $img1);
  $resources->{$page_url} = {
    text => drupal_page ($manifest_url, $meta_url,
                         qq{<a href="/terms-$key">利用規約</a>}),
  };
  $resources->{$current->legal_url_prefix . 'websites.json'} = {
    json => [
      {
        terms_url => $terms_url,
        source => {type => 'packref', url => "https://hoge/$key/terms.json"},
        legal_key => "$key-terms",
      },
    ],
  };
  $resources->{"https://hoge/$key/terms.json"} = {
    json => {type => 'packref', source => {type => 'files'}},
  };
  return $current->prepare (
    { $book_id => {type => 'drupal', url => $page_url} },
    $resources,
  )->then (sub {
    return $current->run ('pull');
  })->then (sub {
    my $r = $_[0];
    test { is $r->{exit_code}, 0 } $current->c;
    return $current->run ('legal', additional => [$book_id, '--json'], jsonl => 1);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 0;
      my $item = $r->{jsonl}->[0];
      is 0+@{$item->{legal}}, 2;
      {
        my $l = $item->{legal}->[0];
        is $l->{type}, 'site_terms';
        is $l->{key}, "$key-terms";
        is $l->{source_type}, 'site';
        is $l->{source_url}, $terms_url;
      }
      is $item->{legal}->[1]->{type}, 'disclaimer';
    } $current->c;
  });
} n => 8, name => 'terms URL in page';

Test {
  my $current = shift;
  my $key = int(rand 100000000);
  my $book_id = "book" . $key;
  my $node_id = "10" . int(rand 10000);
  my $page_url = "https://hoge/books/$book_id";
  my $manifest_url = "https://hoge/iiif/books/$book_id/manifest.json";
  my $meta_url = "https://hoge/db_books/export/json/$node_id";
  my $img1 = "https://hoge/iiif/2/$book_id%2F001.tif/full/max/0/default.jpg";
  my $terms_url = "https://hoge/terms-$key";
  my $resources = drupal_resources
      ($current, $book_id, $page_url, $manifest_url, $meta_url, $img1);
  $resources->{$page_url} = {
    text => drupal_page ($manifest_url, $meta_url,
                         qq{<a href="/terms-$key">二次利用に際してのお願い</a>}),
  };
  $resources->{$current->legal_url_prefix . 'websites.json'} = {
    json => [
      {
        terms_url => $terms_url,
        source => {type => 'packref', url => "https://hoge/$key/terms.json"},
        legal_key => "$key-terms",
      },
    ],
  };
  $resources->{"https://hoge/$key/terms.json"} = {
    json => {type => 'packref', source => {type => 'files'}},
  };
  return $current->prepare (
    { $book_id => {type => 'drupal', url => $page_url} },
    $resources,
  )->then (sub {
    return $current->run ('pull');
  })->then (sub {
    my $r = $_[0];
    test { is $r->{exit_code}, 0 } $current->c;
    return $current->run ('legal', additional => [$book_id, '--json'], jsonl => 1);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 0;
      my $item = $r->{jsonl}->[0];
      is 0+@{$item->{legal}}, 2;
      {
        my $l = $item->{legal}->[0];
        is $l->{type}, 'site_terms';
        is $l->{key}, "$key-terms";
        is $l->{source_type}, 'site';
        is $l->{source_url}, $terms_url;
      }
      is $item->{legal}->[1]->{type}, 'disclaimer';
    } $current->c;
  });
} n => 8, name => 'terms URL in page';

Run;

=head1 LICENSE

Copyright 2026 Wakaba <wakaba@suikawiki.org>.

This library is free software; you can redistribute it and/or modify
it under the same terms as Perl itself.

=cut

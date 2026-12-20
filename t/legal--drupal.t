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

Test {
  my $current = shift;
  my $book_id = "book" . int(rand 100000000);
  my $page_url = "https://hoge/item/$book_id";
  my $manifest_url = "https://hoge/iiif/metadata_manifest/$book_id/manifest.json";
  my $rights_url = "https://hoge/license-$book_id";
  my $service = "https://hoge/iiif/3/$book_id%2F001_0.ptif";
  my $img = "$service/full/max/0/default.jpg";
  return $current->prepare (
    { $book_id => {type => 'drupal', url => $page_url} },
    {
      $page_url => {
        text => qq{<html><head>
<meta name="Generator" content="Drupal 11" /></head><body>
<a href="$manifest_url">マニフェスト</a></body></html>},
      },
      $manifest_url => {json => {
        '@context' => 'http://iiif.io/api/presentation/3/context.json',
        id => $manifest_url,
        type => 'Manifest',
        label => {ja => ['テスト資料']},
        rights => $rights_url,
        items => [{
          id => "https://hoge/iiif/canvas/1",
          type => 'Canvas',
          label => {ja => ['1']},
          items => [{
            id => "https://hoge/iiif/canvas/1/1",
            type => 'AnnotationPage',
            items => [{
              id => "https://hoge/iiif/annotation/1",
              type => 'Annotation',
              motivation => 'painting',
              body => {
                id => "$service/full/4000,/0/default.jpg",
                type => 'Image',
                format => 'image/jpeg',
                service => [{id => $service,
                             type => 'ImageService3',
                             profile => 'level2'}],
              },
            }],
          }],
        }],
      }},
      $img => {text => "IMG", mime => 'image/jpeg'},
      $current->legal_url_prefix . 'packref.json' => {
        json => {type => 'packref', source => {type => 'files', files => {
          'file:r:ckan.json' => {url => 'ckan.json'},
          'file:r:dcatus.json' => {url => 'dcatus.json'},
          'file:r:iiif.json' => {url => 'iiif.json'},
          'file:r:websites.json' => {url => 'websites.json'},
          'file:r:info.json' => {url => 'info.json'},
        }}},
      },
      $current->legal_url_prefix . 'iiif.json' => {
        json => [{url => $rights_url, is => 'example-iiif-rights'}],
      },
      $current->legal_url_prefix . 'info.json' => {
        json => {'example-iiif-rights' => {is_free => 'free'}},
      },
      $current->legal_url_prefix . 'websites.json' => {json => []},
    },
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
      my ($l) = grep { ($_->{key} // '') eq 'example-iiif-rights' }
          @{$item->{legal}};
      ok !!$l;
      is $l->{type}, 'license' if $l;
      is $l->{source_type}, 'package' if $l;
      is $l->{source_url}, $manifest_url if $l;
      ok !defined $l->{license_url} if $l;
      is $l->{is_free}, 'free' if $l;
      is $item->{legal}->[1]->{type}, 'disclaimer';
    } $current->c;
  });
} n => 10, name => 'rights in manifest';

Test {
  my $current = shift;
  my $book_id = "book" . int(rand 100000000);
  my $page_url = "https://hoge/item/$book_id";
  my $manifest_url = "https://hoge/iiif/metadata_manifest/$book_id/manifest.json";
  my $cc_url = "http://creativecommons.org/publicdomain/mark/1.0/";
  my $service = "https://hoge/iiif/3/$book_id%2F001_0.ptif";
  my $img = "$service/full/max/0/default.jpg";
  return $current->prepare (
    { $book_id => {type => 'drupal', url => $page_url} },
    {
      $page_url => {
        text => qq{<html><head>
<meta name="Generator" content="Drupal 11" /></head><body>
<div class="field field--name-body field--type-text-with-summary field--label-hidden field--item"><p>資料画像は <a href="$cc_url" rel="license"><img alt="Public Domain Mark" src="https://hoge/pd.png"></a> で公開しております。</p></div>
</body></html>},
      },
      $manifest_url => {json => {
        '@context' => 'http://iiif.io/api/presentation/3/context.json',
        id => $manifest_url,
        type => 'Manifest',
        items => [{
          id => "https://hoge/iiif/canvas/1",
          type => 'Canvas',
          items => [{
            id => "https://hoge/iiif/canvas/1/1",
            type => 'AnnotationPage',
            items => [{
              id => "https://hoge/iiif/annotation/1",
              type => 'Annotation',
              motivation => 'painting',
              body => {
                id => "$service/full/4000,/0/default.jpg",
                type => 'Image',
                format => 'image/jpeg',
                service => [{id => $service,
                             type => 'ImageService3',
                             profile => 'level2'}],
              },
            }],
          }],
        }],
      }},
      $img => {text => "IMG", mime => 'image/jpeg'},
      $current->legal_url_prefix . 'packref.json' => {
        json => {type => 'packref', source => {type => 'files', files => {
          'file:r:ckan.json' => {url => 'ckan.json'},
          'file:r:dcatus.json' => {url => 'dcatus.json'},
          'file:r:iiif.json' => {url => 'iiif.json'},
          'file:r:websites.json' => {url => 'websites.json'},
          'file:r:info.json' => {url => 'info.json'},
        }}},
      },
      $current->legal_url_prefix . 'iiif.json' => {
        json => [{url => $cc_url, is => 'CC-PDM-1.0'}],
      },
      $current->legal_url_prefix . 'info.json' => {
        json => {'CC-PDM-1.0' => {is_free => 'free'}},
      },
      $current->legal_url_prefix . 'websites.json' => {json => []},
    },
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
      my ($l) = grep { ($_->{key} // '') eq 'CC-PDM-1.0' }
          @{$item->{legal}};
      ok !!$l;
      is $l->{type}, 'license' if $l;
      is $l->{source_type}, 'package' if $l;
      is $l->{source_url}, $page_url if $l;
      ok !defined $l->{license_url} if $l;
      is $l->{is_free}, 'free' if $l;
      is $item->{legal}->[1]->{type}, 'disclaimer';
    } $current->c;
  });
} n => 10, name => 'license URL in page HTML';

Test {
  my $current = shift;
  my $book_id = "book" . int(rand 100000000);
  my $page_url = "https://hoge/item/$book_id";
  my $manifest_url = "https://hoge/iiif/metadata_manifest/$book_id/manifest.json";
  my $known_url = "http://creativecommons.org/publicdomain/mark/1.0/";
  my $cc_url = "http://creativecommons.org/licenses/by/4.0/";
  my $service = "https://hoge/iiif/3/$book_id%2F001_0.ptif";
  my $img = "$service/full/max/0/default.jpg";
  return $current->prepare (
    { $book_id => {type => 'drupal', url => $page_url} },
    {
      $page_url => {
        text => qq{<html><head>
<meta name="Generator" content="Drupal 11" /></head><body>
<div class="field field--name-body field--type-text-with-summary field--label-hidden field--item"><p>資料画像は <a href="$cc_url" rel="license"><img alt="CC BY" src="https://hoge/cc.png"></a> で公開しております。</p></div>
</body></html>},
      },
      $manifest_url => {json => {
        '@context' => 'http://iiif.io/api/presentation/3/context.json',
        id => $manifest_url,
        type => 'Manifest',
        items => [{
          id => "https://hoge/iiif/canvas/1",
          type => 'Canvas',
          items => [{
            id => "https://hoge/iiif/canvas/1/1",
            type => 'AnnotationPage',
            items => [{
              id => "https://hoge/iiif/annotation/1",
              type => 'Annotation',
              motivation => 'painting',
              body => {
                id => "$service/full/4000,/0/default.jpg",
                type => 'Image',
                format => 'image/jpeg',
                service => [{id => $service,
                             type => 'ImageService3',
                             profile => 'level2'}],
              },
            }],
          }],
        }],
      }},
      $img => {text => "IMG", mime => 'image/jpeg'},
      $current->legal_url_prefix . 'packref.json' => {
        json => {type => 'packref', source => {type => 'files', files => {
          'file:r:ckan.json' => {url => 'ckan.json'},
          'file:r:dcatus.json' => {url => 'dcatus.json'},
          'file:r:iiif.json' => {url => 'iiif.json'},
          'file:r:websites.json' => {url => 'websites.json'},
          'file:r:info.json' => {url => 'info.json'},
        }}},
      },
      $current->legal_url_prefix . 'iiif.json' => {
        json => [{url => $known_url, is => 'CC-PDM-1.0'}],
      },
      $current->legal_url_prefix . 'info.json' => {
        json => {'CC-PDM-1.0' => {is_free => 'free'}},
      },
      $current->legal_url_prefix . 'websites.json' => {json => []},
    },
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
      my ($l) = grep { ($_->{license_url} // '') eq $cc_url }
          @{$item->{legal}};
      ok !!$l;
      is $l->{key}, '-ddsd-drupal-license' if $l;
      is $l->{is_free}, 'unknown' if $l;
      is $item->{legal}->[1]->{type}, 'disclaimer';
    } $current->c;
  });
} n => 7, name => 'license URL not in iiif.json';

Run;

=head1 LICENSE

Copyright 2026 Wakaba <wakaba@suikawiki.org>.

This library is free software; you can redistribute it and/or modify
it under the same terms as Perl itself.

=cut

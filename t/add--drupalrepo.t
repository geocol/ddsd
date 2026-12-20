use strict;
use utf8;
use warnings;
use Path::Tiny;
use Digest::SHA qw(sha256_hex);
use lib glob path (__FILE__)->parent->parent->child ('t_deps/lib');
use Tests;

sub drupal_page {
  my ($manifest_url, $meta_url) = @_;
  my @links;
  push @links, qq{<a href="$manifest_url" class="link-manifest">マニフェスト</a>}
      if defined $manifest_url;
  push @links, qq{<a href="$meta_url">JSON</a>}
      if defined $meta_url;
  return qq{<!DOCTYPE html><html><head>
<meta name="Generator" content="Drupal 11 (https://www.drupal.org)" />
<title>Test</title></head><body>
@links
<script type="application/json" data-drupal-selector="drupal-settings-json">{"path":{"currentPath":"node\\/12345"}}</script>
</body></html>};
} # drupal_page

sub drupal_iframe_page ($;$) {
  my ($manifest_url, $extra) = @_;
  $extra //= '';
  return qq{<!DOCTYPE html><html lang="ja"><head>
<meta name="Generator" content="Drupal 11 (https://www.drupal.org)" />
<title>Test</title></head><body>
<div class="iiif-viewer">
<iframe class="viewer-iframe" src="/libraries/mirador/mirador.html?manifest=$manifest_url"></iframe>
</div>
<h1 class="page-header"><span>HTML タイトル</span></h1>
$extra
<script type="application/json" data-drupal-selector="drupal-settings-json">{"path":{"currentPath":"node\\/12345"}}</script>
</body></html>};
} # drupal_iframe_page

sub manifest_v2 (@) {
  my @images = @_;
  my $i = 0;
  return {
    '@context' => 'http://iiif.io/api/presentation/2/context.json',
    '@type' => 'sc:Manifest',
    sequences => [
      {
        '@type' => 'sc:Sequence',
        canvases => [map {
          $i++;
          {
            '@id' => "https://hoge/iiif/2/canvas/$i",
            '@type' => 'sc:Canvas',
            label => "page $i",
            images => [
              {
                '@type' => 'oa:Annotation',
                motivation => 'sc:painting',
                resource => $_,
              },
            ],
          };
        } @images],
      },
    ],
  };
} # manifest_v2

sub image_resource (%) {
  my (%args) = @_;
  return {
    '@id' => $args{id},
    '@type' => 'dctypes:Image',
    format => 'image/jpeg',
    (defined $args{service} ? (service => {
      '@id' => $args{service},
      '@context' => 'http://iiif.io/api/image/2/context.json',
      profile => 'http://iiif.io/api/image/2/level1.json',
    }) : ()),
  };
} # image_resource

Test {
  my $current = shift;
  my $key = int(rand 100000000);
  my $book_id = "book" . $key;
  my $node_id = "10" . int(rand 10000);
  my $page_url = "https://hoge/books/$book_id";
  my $manifest_url = "https://hoge/iiif/books/$book_id/manifest.json";
  my $meta_url = "https://hoge/db_books/export/json/$node_id";
  my $img1 = "https://hoge/iiif/2/$book_id%2F001.tif/full/max/0/default.jpg";
  my $img2 = "https://hoge/iiif/2/$book_id%2F002.tif/full/max/0/default.jpg";
  return $current->prepare (
    undef,
    {
      $page_url => {
        text => drupal_page ($manifest_url, "/db_books/export/json/$node_id"),
      },
      $meta_url => {
        json => [{title => "テスト資料", id => $book_id}],
      },
      $manifest_url => {
        json => manifest_v2 (
          image_resource (id => "https://hoge/iiif/2/$book_id/001",
                          service => "https://hoge/iiif/2/$book_id%2F001.tif"),
          image_resource (id => "https://hoge/iiif/2/$book_id/002",
                          service => "https://hoge/iiif/2/$book_id%2F002.tif"),
        ),
      },
      $img1 => {text => "IMG1", mime => 'image/jpeg'},
      $img2 => {text => "IMG2", mime => 'image/jpeg'},
    },
  )->then (sub {
    return $current->run ('add', additional => [$page_url]);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 0;
    } $current->c;
    return $current->check_files ([
      {path => "config/ddsd/packages.json", json => sub {
         my $json = shift;
         ok $json->{$book_id};
         {
           my $item = $json->{$book_id};
           is $item->{type}, 'drupal';
           is $item->{url}, $page_url;
         }
       }},
      {path => "local/data/$book_id/index.json", json => sub {
         my $json = shift;
         is $json->{type}, 'datasnapshot';
         is ref $json->{items}, 'HASH';
         is 0+keys %{$json->{items}}, 5;
         ok $json->{items}->{'meta:page.html'};
         ok $json->{items}->{'meta:drupal.json'};
         ok $json->{items}->{'meta:manifest.json'};
         ok $json->{items}->{'image:1'};
         ok $json->{items}->{'image:2'};
         is $json->{items}->{'image:1'}->{rev}->{url}, $img1;
         is $json->{items}->{'image:2'}->{rev}->{url}, $img2;
         ok ! $json->{items}->{'image:1'}->{rev}->{insecure};
         ok ! $json->{items}->{'image:2'}->{rev}->{insecure};
       }},
      {path => "local/data/$book_id/files/${book_id}_001.jpeg", text => "IMG1"},
      {path => "local/data/$book_id/files/${book_id}_002.jpeg", text => "IMG2"},
    ]);
  });
} n => 19, name => 'add drupal iiif book';

Test {
  my $current = shift;
  my $key = int(rand 100000000);
  my $book_id = "book" . $key;
  my $node_id = "10" . int(rand 10000);
  my $page_url = "https://hoge/books/$book_id";
  my $manifest_url = "https://hoge/iiif/books/$book_id/manifest.json";
  my $meta_url = "https://hoge/db_books/export/json/$node_id";
  my $service = "https://hoge/iiif/3/$book_id%2F003.tif";
  my $img = "$service/full/max/0/default.jpg";
  return $current->prepare (
    undef,
    {
      $page_url => {
        text => drupal_page ($manifest_url, $meta_url),
      },
      $meta_url => {
        json => [{title => "テスト資料", id => $book_id}],
      },
      $manifest_url => {
        json => {
          '@context' => 'http://iiif.io/api/presentation/3/context.json',
          id => $manifest_url,
          type => 'Manifest',
          label => {none => ['テスト資料']},
          items => [
            {
              id => "https://hoge/iiif/3/canvas/1",
              type => 'Canvas',
              label => {none => ['page 1']},
              items => [
                {
                  id => "https://hoge/iiif/3/page/1",
                  type => 'AnnotationPage',
                  items => [
                    {
                      id => "https://hoge/iiif/3/annotation/1",
                      type => 'Annotation',
                      body => {
                        id => "https://hoge/iiif/3/image/1",
                        type => 'Image',
                        service => [
                          {
                            id => $service,
                            type => 'ImageService3',
                            profile => 'level1',
                          },
                        ],
                      },
                    },
                  ],
                },
              ],
            },
          ],
        },
      },
      $img => {text => "IMG3", mime => 'image/jpeg'},
    },
  )->then (sub {
    return $current->run ('add', additional => [$page_url]);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 0;
    } $current->c;
    return $current->check_files ([
      {path => "local/data/$book_id/index.json", json => sub {
         my $json = shift;
         is 0+keys %{$json->{items}}, 4;
         ok $json->{items}->{'image:1'};
         is $json->{items}->{'image:1'}->{rev}->{url}, $img;
         ok ! $json->{items}->{'image:1'}->{rev}->{insecure};
       }},
      {path => "local/data/$book_id/files/${book_id}_003.jpeg", text => "IMG3"},
    ]);
  });
} n => 7, name => 'IIIF Presentation v3';

Test {
  my $current = shift;
  my $key = int(rand 100000000);
  my $book_id = "book" . $key;
  my $node_id = "10" . int(rand 10000);
  my $page_url = "https://hoge/books/$book_id";
  my $manifest_url = "https://hoge/iiif/books/$book_id/manifest.json";
  my $meta_url = "https://hoge/db_books/export/json/$node_id";
  my $direct_url = "https://hoge/files/$book_id.jpg";
  my $service = "https://hoge/iiif/2/$book_id%2F005.tif";
  my $img = "$service/full/max/0/default.jpg";
  return $current->prepare (
    undef,
    {
      $page_url => {
        text => drupal_page ($manifest_url, $meta_url),
      },
      $meta_url => {
        json => [{title => "テスト資料", id => $book_id}],
      },
      $manifest_url => {
        json => manifest_v2 (
          image_resource (id => "[paragraph:field_filepath]"),
          image_resource (id => $direct_url),
          image_resource (id => "https://hoge/iiif/2/$book_id/005",
                          service => $service),
        ),
      },
      $direct_url => {text => "DIRECT", mime => 'image/jpeg'},
      $img => {text => "IMG5", mime => 'image/jpeg'},
    },
  )->then (sub {
    return $current->run ('add', additional => [$page_url]);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 0;
    } $current->c;
    return $current->check_files ([
      {path => "local/data/$book_id/index.json", json => sub {
         my $json = shift;
         is 0+keys %{$json->{items}}, 5;
         ok ! $json->{items}->{'image:1'};
         ok $json->{items}->{'image:2'};
         is $json->{items}->{'image:2'}->{rev}->{url}, $direct_url;
         ok $json->{items}->{'image:3'};
         is $json->{items}->{'image:3'}->{rev}->{url}, $img;
       }},
      {path => "local/data/$book_id/files/image-2.jpeg", text => "DIRECT"},
      {path => "local/data/$book_id/files/${book_id}_005.jpeg", text => "IMG5"},
    ]);
  });
} n => 10, name => 'template URL and direct image URL';

Test {
  my $current = shift;
  my $key = int(rand 100000000);
  my $book_id = "book" . $key;
  my $node_id = "10" . int(rand 10000);
  my $page_url = "https://hoge/books/$book_id";
  my $manifest_url = "https://hoge/iiif/books/$book_id/manifest.json";
  my $meta_url = "https://hoge/db_books/export/json/$node_id";
  my $img1 = "https://hoge/iiif/2/$book_id%2F001.tif/full/max/0/default.jpg";
  my $img2 = "https://hoge/iiif/2/$book_id%2F002.tif/full/max/0/default.jpg";
  return $current->prepare (
    undef,
    {
      $page_url => {
        text => drupal_page ($manifest_url, $meta_url),
      },
      $meta_url => {
        json => [{title => "テスト資料", id => $book_id}],
      },
      $manifest_url => {
        json => manifest_v2 (
          image_resource (id => "https://hoge/iiif/2/$book_id/001",
                          service => "https://hoge/iiif/2/$book_id%2F001.tif"),
          image_resource (id => "https://hoge/iiif/2/$book_id/002",
                          service => "https://hoge/iiif/2/$book_id%2F002.tif"),
        ),
      },
      $img1 => {text => "IMG1", mime => 'image/jpeg'},
      $img2 => {status => 404, text => "not found"},
    },
  )->then (sub {
    return $current->run ('add', additional => [$page_url]);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 12;
    } $current->c;
    return $current->check_files ([
      {path => "local/data/$book_id/index.json", json => sub {
         my $json = shift;
         is 0+keys %{$json->{items}}, 4;
         ok $json->{items}->{'image:1'};
         ok ! $json->{items}->{'image:2'};
       }},
      {path => "local/data/$book_id/files/${book_id}_001.jpeg", text => "IMG1"},
      {path => "local/data/$book_id/files/${book_id}_002.jpeg", is_none => 1},
      {path => "config/ddsd/packages.json", json => sub {
         my $json = shift;
         ok $json->{$book_id}->{files}->{'image:2'}->{skip};
       }},
    ]);
  });
} n => 7, name => 'image 404';

Test {
  my $current = shift;
  my $key = int(rand 100000000);
  my $book_id = "book" . $key;
  my $node_id = "10" . int(rand 10000);
  my $page_url = "https://hoge/books/$book_id";
  my $meta_url = "https://hoge/db_books/export/json/$node_id";
  return $current->prepare (
    undef,
    {
      $page_url => {
        text => drupal_page (undef, $meta_url),
      },
      $meta_url => {
        json => [{title => "テスト資料", id => $book_id}],
      },
    },
  )->then (sub {
    return $current->run ('add', additional => [$page_url], logs => 1);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 0;
      ok scalar grep { ($_->{error}->{type} // '') eq 'drupal manifest url not found' }
          @{$r->{logs} or []};
    } $current->c;
    return $current->check_files ([
      {path => "local/data/$book_id/index.json", json => sub {
         my $json = shift;
         is 0+keys %{$json->{items}}, 2;
         ok $json->{items}->{'meta:page.html'};
         ok $json->{items}->{'meta:drupal.json'};
         ok ! $json->{items}->{'meta:manifest.json'};
       }},
    ]);
  });
} n => 7, name => 'no manifest link';

Test {
  my $current = shift;
  my $book_id = "book" . int(rand 100000000);
  my $page_url = "https://hoge/books/$book_id";
  my $manifest_url = "https://hoge/iiif/books/$book_id/manifest.json";
  my $meta_url = "https://hoge/db_books/export/json/12345";
  my %resources;
  my @canvases;
  my @image_urls;
  for my $i (1..12) {
    my $svc = "https://hoge/iiif/2/$book_id%2F" . sprintf ('%03d', $i) . ".tif";
    $resources{"$svc/full/max/0/default.jpg"} = {text => "IMG$i", mime => 'image/jpeg'};
    $image_urls[$i] = "$svc/full/max/0/default.jpg";
    push @canvases, {
      '@id' => "https://hoge/iiif/2/canvas/$i", '@type' => 'sc:Canvas',
      images => [{
        '@type' => 'oa:Annotation', motivation => 'sc:painting',
        resource => {
          '@id' => "https://hoge/iiif/2/$book_id/$i",
          '@type' => 'dctypes:Image',
          service => { '@id' => $svc },
        },
      }],
    };
  }
  my $get_counts = sub {
    my $counts = {};
    return Promise->all ([map {
      my $u = $_;
      $current->get_access_count ($u)->then (sub { $counts->{$u} = $_[0] })
    } @image_urls[1..12]])->then (sub {
      return $counts;
    });
  }; # $get_counts
  return $current->prepare (
    undef,
    {
      $page_url => {
        text => qq{<html><head><meta name="Generator" content="Drupal 11" /></head><body>
<a href="$manifest_url">manifest</a><a href="$meta_url">JSON</a></body></html>},
      },
      $meta_url => {json => [{title => "T", id => $book_id}]},
      $manifest_url => {json => {
        '@context' => 'http://iiif.io/api/presentation/2/context.json',
        '@type' => 'sc:Manifest',
        sequences => [{ '@type' => 'sc:Sequence', canvases => \@canvases }],
      }},
      %resources,
    },
  )->then (sub {
    return $current->run ('add', additional => ['--min', $page_url]);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 0;
    } $current->c;
    return $get_counts->()->then (sub {
      my $counts = shift;
      test {
        for my $i (1..12) {
          is $counts->{$image_urls[$i]}, 0, $image_urls[$i];
        }
      } $current->c;
      return $current->check_files ([
        {path => "local/data/$book_id/index.json", json => sub {
           my $json = shift;
           is 0+grep ({ /^image:/ } keys %{$json->{items}}), 0;
           ok $json->{items}->{'meta:manifest.json'};
         }},
        {path => "config/ddsd/packages.json", json => sub {
           my $json = shift;
           is 0+grep ({ $json->{$book_id}->{files}->{"image:$_"}->{skip} } 1..12), 12;
         }},
      ]);
    });
  })->then (sub {
    ## The skipped images are fetched later by |use --all|.
    return $current->run ('use', additional => [$book_id, '--all']);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 0;
    } $current->c;
    return $get_counts->()->then (sub {
      my $counts = shift;
      test {
        for my $i (1..12) {
          is $counts->{$image_urls[$i]}, 1, $image_urls[$i];
        }
      } $current->c;
      return $current->check_files ([
        {path => "local/data/$book_id/index.json", json => sub {
           my $json = shift;
           is 0+grep ({ /^image:/ } keys %{$json->{items}}), 12;
         }},
      ]);
    });
  });
} n => 32, name => '--min limits fetches';

Test {
  my $current = shift;
  my $book_id = "book" . int(rand 100000000);
  my $node_id = "10" . int(rand 10000);
  my $page_url = "https://hoge/books/$book_id";
  my $manifest_url = "https://hoge/iiif/books/$book_id/manifest.json";
  my $meta_url = "https://hoge/db_books/export/json/$node_id";
  my $img1 = "https://hoge/iiif/2/$book_id%2F001.tif/full/max/0/default.jpg";
  return $current->prepare (
    undef,
    {
      $page_url => {
        text => drupal_page ($manifest_url, "/db_books/export/json/$node_id"),
      },
      $meta_url => {
        json => [{title => "テスト資料", id => $book_id}],
      },
      $manifest_url => {
        json => manifest_v2 (
          image_resource (id => "https://hoge/iiif/2/$book_id/001",
                          service => "https://hoge/iiif/2/$book_id%2F001.tif"),
        ),
      },
      $img1 => {text => "IMG1", mime => 'image/jpeg'},
    },
  )->then (sub {
    return $current->run ('add', additional => [$page_url]);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 0;
    } $current->c;
    return $current->check_files ([
      {path => "local/data/$book_id/index.json", json => sub {
         my ($json, $path) = @_;
         is 0+keys %{$json->{items}}, 4;
         is $json->{items}->{'meta:page.html'}->{files}->{data},
             'package/page.html';
         is $json->{items}->{'meta:drupal.json'}->{files}->{data},
             'package/drupal.json';
         is $json->{items}->{'meta:manifest.json'}->{files}->{data},
             'package/manifest.json';
         is $json->{items}->{'image:1'}->{files}->{data},
             "files/${book_id}_001.jpeg";
         my $data_ok = 0;
         for my $item (values %{$json->{items}}) {
           my $data = $path->parent->child ($item->{files}->{data})->slurp_raw;
           $data_ok++ if sha256_hex ($data) eq $item->{rev}->{sha256};
           $data_ok++ if length ($data) == $item->{rev}->{length};
         }
         is $data_ok, 8;
      }},
      {path => $current->repo_path ('drupal', $page_url)->child ('index.json'),
       json => sub {
         my ($json, $path) = @_;
         is $json->{type}, 'drupal';
         is ref $json->{items}, 'HASH';
         is 0+keys %{$json->{items}}, 4;
         my $urls = {};
         my $found = 0;
         my $sha_ok = 0;
         my $url_ok = 0;
         for my $item (values %{$json->{items}}) {
           $urls->{$item->{rev}->{url}} = $item->{type};
           $found++ if $path->parent->child ($item->{files}->{data})->is_file;
           $found++ if $path->parent->child ($item->{files}->{meta})->is_file;
           my $data = $path->parent->child ($item->{files}->{data})->slurp_raw;
           $sha_ok++ if sha256_hex ($data) eq $item->{rev}->{sha256};
           $sha_ok++ if length ($data) == $item->{rev}->{length};
           $url_ok++ if $item->{rev}->{url} eq $item->{rev}->{original_url};
         }
         is $urls->{$page_url}, 'meta';
         is $urls->{$meta_url}, 'meta';
         is $urls->{$manifest_url}, 'meta';
         is $urls->{$img1}, 'file';
         is $found, 8;
         is $sha_ok, 8;
         is $url_ok, 4;
         is 0+keys %{$json->{urls}}, 4;
         is 0+keys %{$json->{url_sha256s}}, 4;
         is $json->{items}->{$json->{urls}->{$page_url}}->{rev}->{url},
             $page_url;
         is $json->{items}->{$json->{urls}->{$img1}}->{rev}->{url},
             $img1;
       }},
      {path => "local/data/$book_id/package/page.html", text => sub {
         like $_[0], qr{<meta name="Generator" content="Drupal};
       }},
      {path => "local/data/$book_id/package/drupal.json", json => sub {
         my $json = shift;
         is ref $json, 'ARRAY';
         is $json->[0]->{title}, 'テスト資料';
      }},
      {path => "local/data/$book_id/package/manifest.json", json => sub {
         is $_[0]->{'@type'}, 'sc:Manifest';
      }},
      {path => "local/data/$book_id/LICENSE", file => 1},
    ]);
  });
} n => 27, name => 'stored data and repository structure';

Test {
  my $current = shift;
  my $book_id = "book" . int(rand 100000000);
  my $page_url = "https://hoge/item/$book_id";
  my $manifest_url = "https://hoge/iiif/metadata_manifest/ID123/manifest.json";
  my $service1 = "https://hoge/iiif/3/ID123%2FID123_00001_0.ptif";
  my $service2 = "https://hoge/iiif/3/ID123%2FID123_00002_0.ptif";
  my $img1 = "$service1/full/max/0/default.jpg";
  my $img2 = "$service2/full/max/0/default.jpg";
  my $canvas = sub {
    my ($n, $service) = @_;
    return {
      id => "https://hoge/iiif/canvas/p$n",
      type => 'Canvas',
      label => {ja => ["$n"]},
      items => [{
        id => "https://hoge/iiif/canvas/p$n/1",
        type => 'AnnotationPage',
        items => [{
          id => "https://hoge/iiif/annotation/p$n-image",
          type => 'Annotation',
          motivation => 'painting',
          body => {
            id => "$service/full/4000,/0/default.jpg",
            type => 'Image',
            format => 'image/jpeg',
            service => [{
              id => $service,
              type => 'ImageService3',
              profile => 'level2',
            }],
          },
          target => "https://hoge/iiif/canvas/p$n",
        }],
      }],
    };
  }; # $canvas
  return $current->prepare (
    undef,
    {
      $page_url => {
        text => drupal_iframe_page ($manifest_url, qq{
<div class="field field--name-field-description field--type-string-long field--label-inline">
  <div class="field--label">内容記述</div>
  <div class="field--items"><div class="field--item">テスト内容記述</div></div>
</div>
<div class="field field--name-field-attribution field--type-string field--label-inline">
  <div class="field--label">所蔵</div>
  <div class="field--item">テスト機関</div>
</div>
}),
      },
      $manifest_url => {
        json => {
          '@context' => 'http://iiif.io/api/presentation/3/context.json',
          id => $manifest_url,
          type => 'Manifest',
          label => {ja => ['テスト資料']},
          metadata => [
            {label => {ja => ['レコードID']}, value => {ja => ['TEST-0001']}},
          ],
          requiredStatement => {
            label => {ja => ['所蔵']},
            value => {ja => ['テスト機関']},
          },
          items => [
            $canvas->(1, $service1),
            $canvas->(2, $service2),
          ],
        },
      },
      $img1 => {text => "IMG1", mime => 'image/jpeg'},
      $img2 => {text => "IMG2", mime => 'image/jpeg'},
    },
  )->then (sub {
    return $current->run ('add', additional => [$page_url]);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 0;
    } $current->c;
    return $current->check_files ([
      {path => "local/data/$book_id/index.json", json => sub {
         my $json = shift;
         is 0+keys %{$json->{items}}, 4;
         ok $json->{items}->{'meta:page.html'};
         ok $json->{items}->{'meta:manifest.json'};
         ok ! $json->{items}->{'meta:drupal.json'};
         ok $json->{items}->{'image:1'};
         ok $json->{items}->{'image:2'};
         is $json->{items}->{'image:1'}->{rev}->{url}, $img1;
         is $json->{items}->{'image:2'}->{rev}->{url}, $img2;
         is $json->{items}->{'image:1'}->{files}->{data},
             'files/ID123_ID123_00001_0.jpeg';
       }},
      {path => "local/data/$book_id/files/ID123_ID123_00001_0.jpeg",
       text => "IMG1"},
      {path => "local/data/$book_id/files/ID123_ID123_00002_0.jpeg",
       text => "IMG2"},
      {path => "local/data/$book_id/package/manifest.json", json => sub {
         is $_[0]->{type}, 'Manifest';
       }},
    ]);
  })->then (sub {
    return $current->run ('ls', additional => [$book_id, '--jsonl'], jsonl => 1);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 0;
      is $r->{jsonl}->[0]->{package_item}->{title}, 'テスト資料';
      is $r->{jsonl}->[0]->{package_item}->{desc}, 'テスト内容記述';
      is $r->{jsonl}->[0]->{package_item}->{org}, 'テスト機関';
      is $r->{jsonl}->[0]->{package_item}->{lang}, 'ja';
    } $current->c;
  });
} n => 19, name => 'IIIF metadata manifest without Drupal metadata export';

Run;

=head1 LICENSE

Copyright 2026 Wakaba <wakaba@suikawiki.org>.

This library is free software; you can redistribute it and/or modify
it under the same terms as Perl itself.

=cut

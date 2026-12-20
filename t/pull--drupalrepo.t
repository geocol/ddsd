use strict;
use warnings;
use Path::Tiny;
use Digest::SHA qw(sha256_hex);
use lib glob path (__FILE__)->parent->parent->child ('t_deps/lib');
use Tests;

sub drupal_page ($;$) {
  my ($manifest_url, $meta_url) = @_;
  my @links;
  push @links, qq{<a href="$manifest_url">マニフェスト</a>}
      if defined $manifest_url;
  push @links, qq{<a href="$meta_url">JSON</a>}
      if defined $meta_url;
  return qq{<!DOCTYPE html><html><head>
<meta name="Generator" content="Drupal 11 (https://www.drupal.org)" />
</head><body>
@links
</body></html>};
} # drupal_page

sub manifest_v2 (@) {
  my @services = @_;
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
            images => [
              {
                '@type' => 'oa:Annotation',
                motivation => 'sc:painting',
                resource => {
                  '@id' => "https://hoge/iiif/2/$i",
                  '@type' => 'dctypes:Image',
                  format => 'image/jpeg',
                  service => { '@id' => $_ },
                },
              },
            ],
          };
        } @services],
      },
    ],
  };
} # manifest_v2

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
  my $resources = {
    $page_url => {
      text => drupal_page ($manifest_url, "/db_books/export/json/$node_id"),
    },
    $meta_url => {json => [{title => "T", id => $book_id}]},
    $manifest_url => {json => manifest_v2 (
      "https://hoge/iiif/2/$book_id%2F001.tif",
      "https://hoge/iiif/2/$book_id%2F002.tif",
    )},
    $img1 => {text => "IMG1", mime => 'image/jpeg'},
    $img2 => {text => "IMG2", mime => 'image/jpeg'},
  };
  return $current->prepare (
    { $book_id => { type => 'drupal', url => $page_url } },
    $resources,
  )->then (sub {
    return $current->run ('pull', additional => []);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 0;
    } $current->c;
    return $current->check_files ([
      {path => "local/data/$book_id/index.json", json => sub {
         my $json = shift;
         is $json->{type}, 'datasnapshot';
         ok $json->{items}->{'meta:page.html'};
         ok $json->{items}->{'meta:drupal.json'};
         ok $json->{items}->{'meta:manifest.json'};
         ok $json->{items}->{'image:1'};
         ok $json->{items}->{'image:2'};
         is $json->{items}->{'image:1'}->{rev}->{url}, $img1;
         is $json->{items}->{'image:2'}->{rev}->{url}, $img2;
       }},
    ]);
  });
} n => 10, name => 'pull';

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
  my $resources = {
    $page_url => {
      text => drupal_page ($manifest_url, "/db_books/export/json/$node_id"),
    },
    $meta_url => {json => [{title => "T", id => $book_id}]},
    $manifest_url => {json => manifest_v2 (
      "https://hoge/iiif/2/$book_id%2F001.tif",
    )},
    $img1 => {text => "IMG1", mime => 'image/jpeg'},
  };
  return $current->prepare (
    { $book_id => { type => 'drupal', url => $page_url } },
    $resources,
  )->then (sub {
    return $current->run ('pull', additional => []);
  })->then (sub {
    my $r = $_[0];
    test { is $r->{exit_code}, 0 } $current->c;
    ## The manifest now has one more image.
    $resources->{$manifest_url} = {json => manifest_v2 (
      "https://hoge/iiif/2/$book_id%2F001.tif",
      "https://hoge/iiif/2/$book_id%2F002.tif",
    )};
    $resources->{$img2} = {text => "IMG2", mime => 'image/jpeg'};
    return $current->prepare (undef, $resources);
  })->then (sub {
    return $current->run ('pull', additional => []);
  })->then (sub {
    my $r = $_[0];
    test { is $r->{exit_code}, 0 } $current->c;
    return $current->check_files ([
      {path => "local/data/$book_id/index.json", json => sub {
         my $json = shift;
         ok $json->{items}->{'meta:manifest.json'};
         ok $json->{items}->{'image:1'};
         is $json->{items}->{'image:1'}->{rev}->{url}, $img1;
         is $json->{items}->{'image:1'}->{rev}->{sha256}, sha256_hex ("IMG1");
         ok $json->{items}->{'image:2'};
         is $json->{items}->{'image:2'}->{rev}->{url}, $img2;
         is $json->{items}->{'image:2'}->{rev}->{sha256}, sha256_hex ("IMG2");
       }},
      {path => "local/data/$book_id/files/${book_id}_002.jpeg", text => "IMG2"},
    ]);
  });
} n => 11, name => 'repull adds image';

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
  my $resources = {
    $page_url => {
      text => drupal_page ($manifest_url, $meta_url),
    },
    $meta_url => {json => [{title => "T", id => $book_id}]},
    $manifest_url => {json => manifest_v2 (
      "https://hoge/iiif/2/$book_id%2F001.tif",
      "https://hoge/iiif/2/$book_id%2F002.tif",
    )},
    $img1 => {text => "IMG1", mime => 'image/jpeg'},
    $img2 => {status => 404, text => "not found"},
  };
  return $current->prepare (
    { $book_id => { type => 'drupal', url => $page_url } },
    $resources,
  )->then (sub {
    return $current->run ('pull', additional => []);
  })->then (sub {
    my $r = $_[0];
    test {
      isnt $r->{exit_code}, 0;
    } $current->c;
    return $current->check_files ([
      {path => "local/data/$book_id/index.json", json => sub {
         my $json = shift;
         ok $json->{items}->{'image:1'};
         ok ! $json->{items}->{'image:2'};
       }},
      {path => "local/data/$book_id/files/${book_id}_001.jpeg", text => "IMG1"},
    ]);
  });
} n => 5, name => 'image fetch failure keeps index';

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
  my $resources = {
    $page_url => {
      text => drupal_page ($manifest_url, $meta_url),
    },
    $meta_url => {json => [{title => "T", id => $book_id}]},
    $manifest_url => {json => manifest_v2 (
      "https://hoge/iiif/2/$book_id%2F001.tif",
    )},
    $img1 => {text => "IMG1", mime => 'image/jpeg'},
    $img2 => {text => "IMG2", mime => 'image/jpeg'},
  };
  my $hash1;
  my $manifest_sha1;
  return $current->prepare (
    { $book_id => { type => 'drupal', url => $page_url } },
    $resources,
  )->then (sub {
    return $current->run ('pull', additional => []);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 0;
    } $current->c;
    return $current->run ('ls', additional => [$book_id, '--jsonl'], jsonl => 1);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 0;
      $hash1 = $r->{jsonl}->[0]->{package_item}->{snapshot_hash};
      ok $hash1;
      $manifest_sha1 = $r->{jsonl}->[3]->{rev}->{sha256};
      ok $manifest_sha1;
    } $current->c;
    ## Update only the page HTML.
    return $current->prepare (undef, {
      $page_url => {
        text => drupal_page ($manifest_url, $meta_url) . "<!-- updated -->",
      },
    });
  })->then (sub {
    return $current->run ('pull', additional => []);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 0;
    } $current->c;
    return $current->run ('ls', additional => [$book_id, '--jsonl'], jsonl => 1);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 0;
      is $r->{jsonl}->[0]->{package_item}->{snapshot_hash}, $hash1;
    } $current->c;
    ## Update the manifest, which is part of the snapshot.
    return $current->prepare (undef, {
      $manifest_url => {json => manifest_v2 (
        "https://hoge/iiif/2/$book_id%2F001.tif",
        "https://hoge/iiif/2/$book_id%2F002.tif",
      )},
    });
  })->then (sub {
    return $current->run ('pull', additional => []);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 0;
    } $current->c;
    return $current->run ('ls', additional => [$book_id, '--jsonl'], jsonl => 1);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 0;
      isnt $r->{jsonl}->[0]->{package_item}->{snapshot_hash}, $hash1;
      isnt $r->{jsonl}->[3]->{rev}->{sha256}, $manifest_sha1;
    } $current->c;
  });
} n => 11, name => 'snapshot hash ignores page.html only change';

Test {
  my $current = shift;
  my $book_id = "book" . int(rand 100000000);
  my $page_url = "https://hoge/item/$book_id";
  my $manifest_url = "https://hoge/iiif/metadata_manifest/$book_id/manifest.json";
  my $service1 = "https://hoge/iiif/3/$book_id%2F001_0.ptif";
  my $service2 = "https://hoge/iiif/3/$book_id%2F002_0.ptif";
  my $img1 = "$service1/full/max/0/default.jpg";
  my $img2 = "$service2/full/max/0/default.jpg";
  my $canvas = sub {
    my ($n, $service) = @_;
    return {
      id => "https://hoge/iiif/canvas/$n",
      type => 'Canvas',
      label => {ja => ["$n"]},
      items => [{
        id => "https://hoge/iiif/canvas/$n/1",
        type => 'AnnotationPage',
        items => [{
          id => "https://hoge/iiif/annotation/$n",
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
    };
  }; # $canvas
  my $resources = {
    $page_url => {
      text => qq{<!DOCTYPE html><html><head>
<meta name="Generator" content="Drupal 11 (https://www.drupal.org)" />
</head><body>
<iframe src="/libraries/mirador/mirador.html?manifest=$manifest_url"></iframe>
</body></html>},
    },
    $manifest_url => {json => {
      '@context' => 'http://iiif.io/api/presentation/3/context.json',
      id => $manifest_url,
      type => 'Manifest',
      label => {ja => ['テスト資料']},
      rights => "https://hoge/license",
      items => [
        $canvas->(1, $service1),
        $canvas->(2, $service2),
      ],
    }},
    $img1 => {text => "IMG1", mime => 'image/jpeg'},
    $img2 => {text => "IMG2", mime => 'image/jpeg'},
  };
  return $current->prepare (
    { $book_id => { type => 'drupal', url => $page_url } },
    $resources,
  )->then (sub {
    return $current->run ('pull', additional => []);
  })->then (sub {
    my $r = $_[0];
    test { is $r->{exit_code}, 0 } $current->c;
    return $current->check_files ([
      {path => "local/data/$book_id/index.json", json => sub {
         my $json = shift;
         is $json->{type}, 'datasnapshot';
         ok $json->{items}->{'meta:page.html'};
         ok $json->{items}->{'meta:manifest.json'};
         ok ! $json->{items}->{'meta:drupal.json'};
         ok $json->{items}->{'image:1'};
         ok $json->{items}->{'image:2'};
         is $json->{items}->{'image:1'}->{rev}->{url}, $img1;
         is $json->{items}->{'image:2'}->{rev}->{url}, $img2;
         is $json->{items}->{'image:1'}->{files}->{data},
             "files/${book_id}_001_0.jpeg";
       }},
      {path => "local/data/$book_id/files/${book_id}_001_0.jpeg",
       text => "IMG1"},
      {path => "local/data/$book_id/files/${book_id}_002_0.jpeg",
       text => "IMG2"},
    ]);
  })->then (sub {
    return $current->run ('ls', additional => [$book_id, '--jsonl'], jsonl => 1);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 0;
      is $r->{jsonl}->[0]->{package_item}->{title}, 'テスト資料';
    } $current->c;
  });
} n => 15, name => 'pull from IIIF metadata manifest';

Run;

=head1 LICENSE

Copyright 2026 Wakaba <wakaba@suikawiki.org>.

This library is free software; you can redistribute it and/or modify
it under the same terms as Perl itself.

=cut

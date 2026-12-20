use strict;
use warnings;
use Path::Tiny;
use lib glob path (__FILE__)->parent->parent->child ('t_deps/lib');
use Tests;

Test {
  my $current = shift;
  my $key = int(rand 100000000);
  my $book_id = "book" . $key;
  my $node_id = "10" . int(rand 10000);
  my $page_url = "https://hoge/books/$book_id";
  my $manifest_url = "https://hoge/iiif/books/$book_id/manifest.json";
  my $meta_url = "https://hoge/db_books/export/json/$node_id";
  my $img1 = "https://hoge/iiif/2/$book_id%2F001.tif/full/max/0/default.jpg";
  my $resources = {
    $page_url => {
      text => qq{<!DOCTYPE html><html><head><meta name="Generator" content="Drupal 11 (https://www.drupal.org)" /></head><body>
<a href="$manifest_url">マニフェスト</a><a href="/db_books/export/json/$node_id">JSON</a></body></html>},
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
    $img1 => {text => "IMG1"},
  };
  return $current->prepare (undef, $resources)->then (sub {
    return $current->run ('add', additional => [$page_url]);
  })->then (sub {
    my $r = $_[0];
    test { is $r->{exit_code}, 0 } $current->c;
    return $current->run ('use', additional => [$book_id, '--all']);
  })->then (sub {
    my $r = $_[0];
    test { is $r->{exit_code}, 0 } $current->c;
    return $current->check_files ([
      {path => "local/data/$book_id/index.json", json => sub {
         my $json = shift;
         ok $json->{items}->{'meta:page.html'};
         ok $json->{items}->{'meta:drupal.json'};
         ok $json->{items}->{'meta:manifest.json'};
         ok $json->{items}->{'image:1'};
         is $json->{items}->{'image:1'}->{rev}->{url}, $img1;
       }},
      {path => "local/data/$book_id/files/${book_id}_001.jpeg", text => "IMG1"},
    ]);
  });
} n => 9, name => 'use --all';

Test {
  my $current = shift;
  my $book_id = "book" . int(rand 100000000);
  my $page_url = "https://hoge/item/$book_id";
  my $manifest_url = "https://hoge/iiif/metadata_manifest/$book_id/manifest.json";
  my @services = map {
    "https://hoge/iiif/3/$book_id%2F" . sprintf ('%03d', $_) . "_0.ptif"
  } 1..11;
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
      items => [map {
        $canvas->($_, $services[$_ - 1])
      } 1..11],
    }},
  };
  for my $i (1..11) {
    $resources->{"$services[$i - 1]/full/max/0/default.jpg"} = {
      text => "IMG$i", mime => 'image/jpeg',
    };
  }
  return $current->prepare (undef, $resources)->then (sub {
    return $current->run ('add', additional => [$page_url]);
  })->then (sub {
    my $r = $_[0];
    test { is $r->{exit_code}, 0 } $current->c;
    return $current->run ('use', additional => [$book_id, '--all']);
  })->then (sub {
    my $r = $_[0];
    test { is $r->{exit_code}, 0 } $current->c;
    return $current->check_files ([
      {path => "local/data/$book_id/index.json", json => sub {
         my $json = shift;
         is 0+grep ({ /^image:/ } keys %{$json->{items}}), 11;
         ok $json->{items}->{'image:11'};
         is $json->{items}->{'image:11'}->{rev}->{url},
             "$services[10]/full/max/0/default.jpg";
       }},
      {path => "local/data/$book_id/files/${book_id}_011_0.jpeg",
       text => "IMG11"},
    ]);
  });
} n => 7, name => 'use --all for IIIF metadata manifest';

Run;

=head1 LICENSE

Copyright 2026 Wakaba <wakaba@suikawiki.org>.

This library is free software; you can redistribute it and/or modify
it under the same terms as Perl itself.

=cut

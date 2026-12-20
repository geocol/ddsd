use strict;
use warnings;
use Path::Tiny;
use Digest::SHA qw(sha256_hex);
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
    $img1 => {text => "IMG1", mime => 'image/jpeg'},
  };
  return $current->prepare (undef, $resources)->then (sub {
    return $current->run ('add', additional => [$page_url]);
  })->then (sub {
    my $r = $_[0];
    test { is $r->{exit_code}, 0 } $current->c;
    return $current->run ('ls', additional => [$book_id, '--jsonl'], jsonl => 1);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 0;
      is 0+@{$r->{jsonl}}, 5;

      is $r->{jsonl}->[0]->{type}, 'package';
      is $r->{jsonl}->[0]->{key}, 'package';
      is $r->{jsonl}->[0]->{package_item}->{title}, 'T';
      is $r->{jsonl}->[0]->{package_item}->{page_url}, $page_url;
      ok $r->{jsonl}->[0]->{package_item}->{snapshot_hash};
      {
        my $expected = sha256_hex join "\x0A", map { "$_->[0]\t$_->[1]" }
            sort { $a->[0] cmp $b->[0] || $a->[1] cmp $b->[1] }
            map { [$r->{jsonl}->[$_]->{key}, $r->{jsonl}->[$_]->{rev}->{sha256}] }
            grep { defined $r->{jsonl}->[$_]->{rev}->{sha256} and
                   $r->{jsonl}->[$_]->{key} ne 'meta:page.html' }
            1..$#{$r->{jsonl}};
        is $r->{jsonl}->[0]->{package_item}->{snapshot_hash}, $expected;
      }

      is $r->{jsonl}->[1]->{type}, 'meta';
      is $r->{jsonl}->[1]->{key}, 'meta:page.html';
      like $r->{jsonl}->[1]->{package_item}->{mime}, qr{^text/html};

      is $r->{jsonl}->[2]->{type}, 'meta';
      is $r->{jsonl}->[2]->{key}, 'meta:drupal.json';
      is $r->{jsonl}->[2]->{package_item}->{mime}, 'application/json';

      is $r->{jsonl}->[3]->{type}, 'meta';
      is $r->{jsonl}->[3]->{key}, 'meta:manifest.json';
      is $r->{jsonl}->[3]->{package_item}->{mime}, 'application/json';

      is $r->{jsonl}->[4]->{type}, 'file';
      is $r->{jsonl}->[4]->{key}, 'image:1';
      is $r->{jsonl}->[4]->{rev}->{url}, $img1;
      like $r->{jsonl}->[4]->{package_item}->{mime}, qr{^image/jpeg};
      ok $r->{jsonl}->[4]->{path};
    } $current->c;
    return $current->run ('ls', additional => [$book_id, '--jsonl', '--with-source-meta'], jsonl => 1);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 0;
      is 0+@{$r->{jsonl}}, 5;
      is $r->{jsonl}->[1]->{source}->{url}, $page_url;
      is $r->{jsonl}->[2]->{source}->{url}, $meta_url;
      is $r->{jsonl}->[3]->{source}->{url}, $manifest_url;
      is $r->{jsonl}->[4]->{source}->{url}, $img1;
    } $current->c;
  });
} n => 29, name => 'ls';

Run;

=head1 LICENSE

Copyright 2026 Wakaba <wakaba@suikawiki.org>.

This library is free software; you can redistribute it and/or modify
it under the same terms as Perl itself.

=cut

use strict;
use utf8;
use warnings;
use Path::Tiny;
use lib glob path (__FILE__)->parent->parent->child ('t_deps/lib');
use Tests;

sub list_page {
  my ($max, $text) = @_;
  my @links = map {
    qq{<li class="pager__item"><a href="?page=$_">$_</a></li>}
  } 0..$max;
  return qq{<!DOCTYPE html><html lang="ja"><head>
<meta name="Generator" content="Drupal 11 (https://www.drupal.org)" />
<title>一覧 | テストサイト</title></head><body>
<h1 class="page-header">テスト一覧</h1>
<ul class="pager">@links</ul>
$text
</body></html>};
} # list_page

Test {
  my $current = shift;
  my $key = int(rand 100000000);
  my $list_url = "https://hoge/books-$key";
  my $page1_url = "$list_url?page=1";
  my $referer = "https://hoge/";
  return $current->prepare (
    undef,
    {
      $list_url => {
        text => list_page (1, qq{<a href="/books-$key/1001">A</a>}),
        require_referer => $referer,
        mime => 'text/html',
      },
      $page1_url => {
        text => list_page (1, qq{<a href="/books-$key/1002">B</a>}),
        require_referer => $referer,
        mime => 'text/html',
      },
    },
  )->then (sub {
    return $current->run ('add', additional => ['--repolist', $list_url]);
  })->then (sub {
    my $r = $_[0];
    test { is $r->{exit_code}, 0 } $current->c;
    return $current->check_files ([
      {path => "config/ddsd/packages.json", json => sub {
         my $json = shift;
         ok $json->{"books-$key"};
         is $json->{"books-$key"}->{type}, 'repolist';
         is $json->{"books-$key"}->{source}->{type}, 'drupallist';
         is $json->{"books-$key"}->{source}->{url}, $list_url;
       }},
      {path => "local/data/books-$key/files/package_list.json", json => sub {
         my $json = shift;
         is ref $json, 'ARRAY';
         is 0+@$json, 2;
         is $json->[0], "https://hoge/books-$key/1001";
         is $json->[1], "https://hoge/books-$key/1002";
       }},
    ]);
  });
} n => 10, name => 'add --repolist';

Test {
  my $current = shift;
  my $key = int(rand 100000000);
  my $packref_url = "https://hoge/packref-$key.json";
  return $current->prepare (
    undef,
    {
      $packref_url => {
        json => {type => 'packref', source => {type => 'files'}},
      },
    },
  )->then (sub {
    return $current->run ('add', additional => ['--repolist', $packref_url]);
  })->then (sub {
    my $r = $_[0];
    test { is $r->{exit_code}, 0 } $current->c;
    return $current->check_files ([
      {path => "local/data/packref-$key/files/package_list.json", json => sub {
         my $json = shift;
         is ref $json, 'ARRAY';
         is 0+@$json, 0;
       }},
    ]);
  });
} n => 4, name => 'add --repolist for non-drupallist upstream';

Run;

=head1 LICENSE

Copyright 2026 Wakaba <wakaba@suikawiki.org>.

This library is free software; you can redistribute it and/or modify
it under the same terms as Perl itself.

=cut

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
  my $book_id = "book" . int(rand 100000000);
  my $list_url = "https://hoge/books-$book_id";
  my $referer = "https://hoge/";
  my $resources = {};
  for my $n (0..2) {
    my $url = $n ? "$list_url?page=$n" : $list_url;
    $resources->{$url} = {
      text => list_page (2, "PAGE $n"),
      require_referer => $referer,
      mime => 'text/html',
    };
  }
  return $current->prepare (undef, $resources)->then (sub {
    return $current->run ('add', additional => ['--min', $list_url]);
  })->then (sub {
    my $r = $_[0];
    test { is $r->{exit_code}, 0 } $current->c;
    return $current->run ('use', additional => ["books-$book_id", '--all']);
  })->then (sub {
    my $r = $_[0];
    test { is $r->{exit_code}, 0 } $current->c;
    return $current->check_files ([
      {path => "local/data/books-$book_id/files/list-0.html", text => sub {
         like $_[0], qr{PAGE 0};
       }},
      {path => "local/data/books-$book_id/files/list-1.html", text => sub {
         like $_[0], qr{PAGE 1};
       }},
      {path => "local/data/books-$book_id/files/list-2.html", text => sub {
         like $_[0], qr{PAGE 2};
       }},
    ]);
  });
} n => 6, name => 'use --all for drupal list';

Run;

=head1 LICENSE

Copyright 2026 Wakaba <wakaba@suikawiki.org>.

This library is free software; you can redistribute it and/or modify
it under the same terms as Perl itself.

=cut

use strict;
use utf8;
use warnings;
use Path::Tiny;
BEGIN { $ENV{TEST_MAX_CONCUR} = 1 }
use lib glob path (__FILE__)->parent->parent->child ('t_deps/lib');
use Tests;
no_shared_ddsd_data;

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
  return $current->prepare (
    {
      $book_id => {
        type => 'repolist',
        source => {type => 'drupallist', url => $list_url},
      },
    },
    {
      $list_url => {
        text => list_page (0, qq{<a href="/books-$book_id/1001">A</a>}),
        require_referer => $referer,
        mime => 'text/html',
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
      {
        my $l = $item->{legal}->[0];
        is $l->{type}, 'license';
        is $l->{key}, '-ddsd-unknown';
        is $l->{source_type}, 'sniffer';
        is $l->{is_free}, 'unknown';
      }
      {
        my $l = $item->{legal}->[1];
        is $l->{type}, 'disclaimer';
        is $l->{key}, '-ddsd-disclaimer';
        is $l->{source_type}, 'sniffer';
        is $l->{is_free}, 'unknown';
      }
      is $item->{is_free}, 'unknown';
    } $current->c;
  });
} n => 12, name => 'no legal';

Run;

=head1 LICENSE

Copyright 2026 Wakaba <wakaba@suikawiki.org>.

This library is free software; you can redistribute it and/or modify
it under the same terms as Perl itself.

=cut

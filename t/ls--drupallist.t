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
  my $page1_url = "$list_url?page=1";
  my $referer = "https://hoge/";
  return $current->prepare (
    { $book_id => { type => 'drupallist', url => $list_url } },
    {
      $list_url => {
        text => list_page (1, "PAGE 0"),
        require_referer => $referer,
        mime => 'text/html',
      },
      $page1_url => {
        text => list_page (1, "PAGE 1"),
        require_referer => $referer,
        mime => 'text/html',
      },
    },
  )->then (sub {
    return $current->run ('pull', additional => []);
  })->then (sub {
    my $r = $_[0];
    test { is $r->{exit_code}, 0 } $current->c;
    return $current->run ('ls', additional => [$book_id, '--jsonl'], jsonl => 1);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 0;
      is 0+@{$r->{jsonl}}, 3;

      is $r->{jsonl}->[0]->{type}, 'package';
      is $r->{jsonl}->[0]->{package_item}->{title}, 'テスト一覧';
      is $r->{jsonl}->[0]->{package_item}->{page_url}, $list_url;
      ok $r->{jsonl}->[0]->{package_item}->{snapshot_hash};

      is $r->{jsonl}->[1]->{type}, 'file';
      is $r->{jsonl}->[1]->{key}, 'file:list:0.html';
      like $r->{jsonl}->[1]->{package_item}->{mime}, qr{^text/html};
      ok $r->{jsonl}->[1]->{path};

      is $r->{jsonl}->[2]->{key}, 'file:list:1.html';
    } $current->c;
    return $current->run ('ls', additional => [$book_id, '--jsonl',
                                              '--with-source-meta'], jsonl => 1);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 0;
      is $r->{jsonl}->[1]->{source}->{url}, $list_url;
      is $r->{jsonl}->[2]->{source}->{url}, $page1_url;
    } $current->c;
  });
} n => 15, name => 'ls drupal list';

Run;

=head1 LICENSE

Copyright 2026 Wakaba <wakaba@suikawiki.org>.

This library is free software; you can redistribute it and/or modify
it under the same terms as Perl itself.

=cut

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
  my $page2_url = "$list_url?page=2";
  my $referer = "https://hoge/";
  my $resources = {
    $list_url => {
      text => list_page (1, "PAGE 0"),
      require_referer => $referer,
    },
    $page1_url => {
      text => list_page (1, "PAGE 1"),
      require_referer => $referer,
    },
  };
  return $current->prepare (
    { $book_id => { type => 'drupallist', url => $list_url } },
    $resources,
  )->then (sub {
    return $current->run ('pull', additional => []);
  })->then (sub {
    my $r = $_[0];
    test { is $r->{exit_code}, 0 } $current->c;
    return $current->check_files ([
      {path => "local/data/$book_id/index.json", json => sub {
         my $json = shift;
         is 0+keys %{$json->{items}}, 2;
         ok $json->{items}->{'file:list:0.html'};
         ok $json->{items}->{'file:list:1.html'};
       }},
      {path => "local/data/$book_id/files/list-0.html", text => sub {
         like $_[0], qr{PAGE 0};
       }},
      {path => "local/data/$book_id/files/list-1.html", text => sub {
         like $_[0], qr{PAGE 1};
       }},
    ]);
  })->then (sub {
    ## The pagination now has one more page.
    return $current->prepare (undef, {
      $list_url => {
        text => list_page (2, "PAGE 0 updated"),
        require_referer => $referer,
      },
      $page1_url => {
        text => list_page (2, "PAGE 1 updated"),
        require_referer => $referer,
      },
      $page2_url => {
        text => list_page (2, "PAGE 2"),
        require_referer => $referer,
      },
    });
  })->then (sub {
    return $current->run ('pull', additional => []);
  })->then (sub {
    my $r = $_[0];
    test { is $r->{exit_code}, 0 } $current->c;
    return $current->check_files ([
      {path => "local/data/$book_id/index.json", json => sub {
         my $json = shift;
         is 0+keys %{$json->{items}}, 3;
         ok $json->{items}->{'file:list:2.html'};
       }},
      {path => "local/data/$book_id/files/list-2.html", text => sub {
         like $_[0], qr{PAGE 2};
       }},
    ]);
  });
} n => 12, name => 'pull drupal list';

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
        status => 404,
        text => "not found",
        require_referer => $referer,
        mime => 'text/html',
      },
    },
  )->then (sub {
    return $current->run ('pull', additional => []);
  })->then (sub {
    my $r = $_[0];
    test { isnt $r->{exit_code}, 0 } $current->c;
    return $current->check_files ([
      {path => "local/data/$book_id/index.json", json => sub {
         my $json = shift;
         ok $json->{items}->{'file:list:0.html'};
         ok ! $json->{items}->{'file:list:1.html'};
       }},
    ]);
  });
} n => 4, name => 'list page fetch failure keeps index';

Run;

=head1 LICENSE

Copyright 2026 Wakaba <wakaba@suikawiki.org>.

This library is free software; you can redistribute it and/or modify
it under the same terms as Perl itself.

=cut

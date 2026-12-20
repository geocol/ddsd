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
    {
      $book_id => {
        type => 'repolist',
        source => {type => 'drupallist', url => $list_url},
      },
    },
    {
      $list_url => {
        text => list_page (1, qq{
<a href="/books-$book_id/1001">A</a>
<a href="/books-$book_id/1002">B</a>
<a href="/books-$book_id/1002">B again</a>
<a href="/books-$book_id/1003?foo=1#x">C</a>
<a href="/books-$book_id?page=1">next</a>
<a href="https://other.test/books-$book_id/1004">external</a>
}),
        require_referer => $referer,
        mime => 'text/html',
      },
      $page1_url => {
        text => list_page (1, qq{
<a href="/books-$book_id/1005">E</a>
<a href="/books-$book_id/1001">A again</a>
}),
        require_referer => $referer,
        mime => 'text/html',
      },
    },
  )->then (sub {
    return $current->run ('pull', additional => []);
  })->then (sub {
    my $r = $_[0];
    test { is $r->{exit_code}, 0 } $current->c;
    return $current->check_files ([
      {path => "local/data/$book_id/index.json", json => sub {
         my $json = shift;
         is 0+keys %{$json->{items}}, 1;
         ok $json->{items}->{'file'};
         is $json->{items}->{'file'}->{files}->{data},
             'files/package_list.json';
       }},
      {path => "local/data/$book_id/files/package_list.json", json => sub {
         my $json = shift;
         is ref $json, 'ARRAY';
         is 0+@$json, 4;
         is $json->[0], "https://hoge/books-$book_id/1001";
         is $json->[1], "https://hoge/books-$book_id/1002";
         is $json->[2], "https://hoge/books-$book_id/1003";
         is $json->[3], "https://hoge/books-$book_id/1005";
       }},
    ]);
  })->then (sub {
    ## The upstream list now has one more item.
    return $current->prepare (undef, {
      $page1_url => {
        text => list_page (1, qq{
<a href="/books-$book_id/1005">E</a>
<a href="/books-$book_id/1006">F</a>
}),
        require_referer => $referer,
        mime => 'text/html',
      },
    });
  })->then (sub {
    return $current->run ('pull', additional => []);
  })->then (sub {
    my $r = $_[0];
    test { is $r->{exit_code}, 0 } $current->c;
    return $current->check_files ([
      {path => "local/data/$book_id/files/package_list.json", json => sub {
         my $json = shift;
         is 0+@$json, 5;
         is $json->[4], "https://hoge/books-$book_id/1006";
       }},
    ]);
  });
} n => 15, name => 'repo list from drupallist';

Test {
  my $current = shift;
  my $book_id = "book" . int(rand 100000000);
  my $file_url = "https://hoge/data-$book_id.txt";
  return $current->prepare (
    {
      $book_id => {
        type => 'repolist',
        source => {type => 'single', url => $file_url},
      },
    },
    {
      $file_url => {text => "not a drupal list"},
    },
  )->then (sub {
    return $current->run ('pull', additional => []);
  })->then (sub {
    my $r = $_[0];
    test { is $r->{exit_code}, 0 } $current->c;
    return $current->check_files ([
      {path => "local/data/$book_id/files/package_list.json", json => sub {
         my $json = shift;
         is ref $json, 'ARRAY';
         is 0+@$json, 0;
       }},
    ]);
  });
} n => 4, name => 'empty list for non-drupallist upstream';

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
        text => list_page (0, ''),
        require_referer => $referer,
        mime => 'text/html',
      },
    },
  )->then (sub {
    return $current->run ('pull', additional => []);
  })->then (sub {
    my $r = $_[0];
    test { is $r->{exit_code}, 0 } $current->c;
    return $current->check_files ([
      {path => "local/data/$book_id/files/package_list.json", json => sub {
         my $json = shift;
         is ref $json, 'ARRAY';
         is 0+@$json, 0;
       }},
    ]);
  });
} n => 4, name => 'empty drupallist upstream';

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
    },
  )->then (sub {
    return $current->run ('pull', additional => []);
  })->then (sub {
    ## The upstream becomes unavailable.
    return $current->prepare (undef, {
      $list_url => {status => 404, text => "not found", mime => 'text/html'},
    });
  })->then (sub {
    return $current->run ('pull', additional => []);
  })->then (sub {
    my $r = $_[0];
    test { ok $r->{exit_code} == 0 || $r->{exit_code} == 12 } $current->c;
    return $current->check_files ([
      {path => "local/data/$book_id/files/package_list.json", json => sub {
         my $json = shift;
         is ref $json, 'ARRAY';
       }},
    ]);
  });
} n => 3, name => 'repull after upstream 404';

Test {
  my $current = shift;
  my $book_id = "book" . int(rand 100000000);
  return $current->prepare (
    { $book_id => {type => 'repolist'} },
    {},
  )->then (sub {
    return $current->run ('pull', additional => []);
  })->then (sub {
    my $r = $_[0];
    test { isnt $r->{exit_code}, 0 } $current->c;
  });
} n => 1, name => 'bad source';

Run;

=head1 LICENSE

Copyright 2026 Wakaba <wakaba@suikawiki.org>.

This library is free software; you can redistribute it and/or modify
it under the same terms as Perl itself.

=cut

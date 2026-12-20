use strict;
use utf8;
use warnings;
use Path::Tiny;
use Digest::SHA qw(sha256_hex);
use lib glob path (__FILE__)->parent->parent->child ('t_deps/lib');
use Tests;

sub list_page {
  my ($max, $text) = @_;
  my @links = map {
    qq{<li class="pager__item"><a href="?page=$_">$_</a></li>}
  } 0..$max;
  ## The pager is far after the sniffing limit of the add command.
  my $filler = "x" x 12000;
  return qq{<!DOCTYPE html><html lang="ja"><head>
<meta name="Generator" content="Drupal 11 (https://www.drupal.org)" />
<title>一覧 | テストサイト</title></head><body>
<h1><a href="/"><img src="/logo.png" alt=""></a></h1>
<h1 class="page-header">テスト一覧</h1>
<p>$filler</p>
<ul class="pager">@links</ul>
$text
</body></html>};
} # list_page

Test {
  my $current = shift;
  my $key = int(rand 100000000);
  my $list_url = "https://hoge/books-$key";
  my $page1_url = "$list_url?page=1";
  my $page2_url = "$list_url?page=2";
  my $referer = "https://hoge/";
  return $current->prepare (
    undef,
    {
      $list_url => {
        text => list_page (2, "PAGE 0"),
        require_referer => $referer,
        mime => 'text/html',
      },
      $page1_url => {
        text => list_page (2, "PAGE 1"),
        require_referer => $referer,
        mime => 'text/html',
      },
      $page2_url => {
        text => list_page (2, "PAGE 2"),
        require_referer => $referer,
        mime => 'text/html',
      },
    },
  )->then (sub {
    return $current->run ('add', additional => [$list_url]);
  })->then (sub {
    my $r = $_[0];
    test { is $r->{exit_code}, 0 } $current->c;
    return $current->check_files ([
      {path => "config/ddsd/packages.json", json => sub {
         my $json = shift;
         ok $json->{"books-$key"};
         is $json->{"books-$key"}->{type}, 'drupallist';
         is $json->{"books-$key"}->{url}, $list_url;
       }},
      {path => "local/data/books-$key/index.json", json => sub {
         my $json = shift;
         is 0+keys %{$json->{items}}, 3;
         ok $json->{items}->{'file:list:0.html'};
         ok $json->{items}->{'file:list:1.html'};
         ok $json->{items}->{'file:list:2.html'};
       }},
      {path => "local/data/books-$key/files/list-0.html", text => sub {
         like $_[0], qr{PAGE 0};
       }},
      {path => "local/data/books-$key/files/list-1.html", text => sub {
         like $_[0], qr{PAGE 1};
       }},
      {path => "local/data/books-$key/files/list-2.html", text => sub {
         like $_[0], qr{PAGE 2};
       }},
    ]);
  })->then (sub {
    return $current->run ('ls', additional => ["books-$key", '--jsonl'], jsonl => 1);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 0;
      is $r->{jsonl}->[0]->{package_item}->{title}, 'テスト一覧';
      is $r->{jsonl}->[0]->{package_item}->{lang}, 'ja';
    } $current->c;
  });
} n => 15, name => 'add drupal list';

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
    return $current->run ('add', additional => [$list_url]);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 12;
    } $current->c;
    return $current->check_files ([
      {path => "local/data/books-$key/index.json", json => sub {
         my $json = shift;
         ok $json->{items}->{'file:list:0.html'};
         ok ! $json->{items}->{'file:list:1.html'};
       }},
    ]);
  });
} n => 4, name => 'list page fetch failure';

Test {
  my $current = shift;
  my $key = int(rand 100000000);
  my $list_url = "https://hoge/books-$key";
  my $page1_url = "$list_url?page=1";
  my $page2_url = "$list_url?page=2";
  my $referer = "https://hoge/";
  my $resources = {
    $list_url => {
      text => list_page (2, "PAGE 0"),
      require_referer => $referer,
      mime => 'text/html',
    },
    $page1_url => {
      text => list_page (2, "PAGE 1"),
      require_referer => $referer,
      mime => 'text/html',
    },
    $page2_url => {
      text => list_page (2, "PAGE 2"),
      require_referer => $referer,
      mime => 'text/html',
    },
  };
  return $current->prepare (undef, $resources)->then (sub {
    return $current->run ('add', additional => ['--min', $list_url]);
  })->then (sub {
    my $r = $_[0];
    test { is $r->{exit_code}, 0 } $current->c;
    return Promise->all ([
      $current->get_access_count ($page1_url),
      $current->get_access_count ($page2_url),
    ])->then (sub {
      my ($c1, $c2) = @{$_[0]};
      test {
        is $c1, 0;
        is $c2, 0;
      } $current->c;
      return $current->check_files ([
        {path => "local/data/books-$key/index.json", json => sub {
           my $json = shift;
           is 0+keys %{$json->{items}}, 0;
         }},
        {path => "config/ddsd/packages.json", json => sub {
           my $json = shift;
           ok $json->{"books-$key"}->{files}->{'file:list:0.html'}->{skip};
           ok $json->{"books-$key"}->{files}->{'file:list:1.html'}->{skip};
           ok $json->{"books-$key"}->{files}->{'file:list:2.html'}->{skip};
         }},
      ]);
    });
  })->then (sub {
    return $current->run ('use', additional => ["books-$key", '--all']);
  })->then (sub {
    my $r = $_[0];
    test { is $r->{exit_code}, 0 } $current->c;
    return Promise->all ([
      $current->get_access_count ($page1_url),
      $current->get_access_count ($page2_url),
    ])->then (sub {
      my ($c1, $c2) = @{$_[0]};
      test {
        is $c1, 1;
        is $c2, 1;
      } $current->c;
      return $current->check_files ([
        {path => "local/data/books-$key/index.json", json => sub {
           my $json = shift;
           is 0+keys %{$json->{items}}, 3;
           ok $json->{items}->{'file:list:2.html'};
         }},
      ]);
    });
  });
} n => 14, name => '--min for drupal list';

Test {
  my $current = shift;
  my $key = int(rand 100000000);
  my $base_url = "https://hoge/search-$key";
  my $input_url = "$base_url?page=8";
  my $page1_url = "$base_url?page=1";
  my $page2_url = "$base_url?page=2";
  my $referer = "https://hoge/";
  return $current->prepare (
    undef,
    {
      $base_url => {
        text => list_page (2, "PAGE 0"),
        require_referer => $referer,
        mime => 'text/html',
      },
      $input_url => {
        text => list_page (2, "PAGE 8 (not used)"),
        require_referer => $referer,
        mime => 'text/html',
      },
      $page1_url => {
        text => list_page (2, "PAGE 1"),
        require_referer => $referer,
        mime => 'text/html',
      },
      $page2_url => {
        text => list_page (2, "PAGE 2"),
        require_referer => $referer,
        mime => 'text/html',
      },
    },
  )->then (sub {
    return $current->run ('add', additional => [$input_url]);
  })->then (sub {
    my $r = $_[0];
    test { is $r->{exit_code}, 0 } $current->c;
    return $current->get_access_count ($input_url);
  })->then (sub {
    my $count = $_[0];
    ## Only the detection by |add|, not the list fetching.
    test { is $count, 1 } $current->c;
    return $current->run ('ls', additional => ["search-$key", '--jsonl',
                                              '--with-source-meta'], jsonl => 1);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 0;
      is $r->{jsonl}->[0]->{package_item}->{page_url}, $base_url;
      is $r->{jsonl}->[1]->{source}->{url}, $base_url;
    } $current->c;
  });
} n => 5, name => 'page parameter in the given URL';

Test {
  my $current = shift;
  my $key = int(rand 100000000);
  my $list_url = "http://hoge/books-$key";
  my $page1_url = "$list_url?page=1";
  my $referer = "http://hoge/";
  return $current->prepare (
    undef,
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
    return $current->run ('add', additional => [$list_url], insecure => 1);
  })->then (sub {
    my $r = $_[0];
    test { is $r->{exit_code}, 0 } $current->c;
    return $current->check_files ([
      {path => "local/data/books-$key/index.json", json => sub {
         my $json = shift;
         is 0+keys %{$json->{items}}, 2;
         ok $json->{items}->{'file:list:0.html'}->{rev}->{insecure};
         ok $json->{items}->{'file:list:1.html'}->{rev}->{insecure};
       }},
    ]);
  });
} n => 5, name => 'insecure URL';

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
    return $current->run ('add', additional => [$list_url]);
  })->then (sub {
    my $r = $_[0];
    test { is $r->{exit_code}, 0 } $current->c;
    return $current->check_files ([
      {path => "local/data/books-$key/index.json", json => sub {
         my ($json, $path) = @_;
         is 0+keys %{$json->{items}}, 2;
         is $json->{items}->{'file:list:0.html'}->{files}->{data},
             'files/list-0.html';
         my $data_ok = 0;
         for my $item (values %{$json->{items}}) {
           my $data = $path->parent->child ($item->{files}->{data})->slurp_raw;
           $data_ok++ if sha256_hex ($data) eq $item->{rev}->{sha256};
           $data_ok++ if length ($data) == $item->{rev}->{length};
         }
         is $data_ok, 4;
       }},
      {path => $current->repo_path ('drupallist', $list_url)->child ('index.json'),
       json => sub {
         my $json = shift;
         is $json->{type}, 'drupallist';
         is 0+keys %{$json->{items}}, 2;
         is 0+keys %{$json->{urls}}, 2;
       }},
    ]);
  });
} n => 8, name => 'stored data and repository structure';

Run;

=head1 LICENSE

Copyright 2026 Wakaba <wakaba@suikawiki.org>.

This library is free software; you can redistribute it and/or modify
it under the same terms as Perl itself.

=cut

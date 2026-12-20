use strict;
use utf8;
use warnings;
use Path::Tiny;
BEGIN { $ENV{TEST_MAX_CONCUR} = 1 }
use lib glob path (__FILE__)->parent->parent->child ('t_deps/lib');
use Tests;
no_shared_ddsd_data;

sub list_page {
  my ($text) = @_;
  return qq{<!DOCTYPE html><html lang="ja"><head>
<meta name="Generator" content="Drupal 11 (https://www.drupal.org)" />
</head><body>
<h1 class="page-header">テスト一覧</h1>
$text
</body></html>};
} # list_page

Test {
  my $current = shift;
  my $book_id = "book" . int(rand 100000000);
  my $list_url = "https://hoge/books-$book_id";
  return $current->prepare (
    { $book_id => {type => 'drupallist', url => $list_url} },
    {
      $list_url => {text => list_page (''), mime => 'text/html'},
    },
  )->then (sub {
    return $current->run ('pull');
  })->then (sub {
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
} n => 11, name => 'no legal';

Test {
  my $current = shift;
  my $book_id = "book" . int(rand 100000000);
  my $list_url = "https://hoge/books-$book_id";
  my $terms_url = "https://hoge/terms-$book_id";
  return $current->prepare (
    { $book_id => {type => 'drupallist', url => $list_url} },
    {
      $list_url => {
        text => list_page (qq{<a href="/terms-$book_id">利用規約</a>}),
        mime => 'text/html',
      },
      $current->legal_url_prefix . 'websites.json' => {
        json => [
          {
            terms_url => $terms_url,
            source => {type => 'packref',
                       url => "https://hoge/$book_id/terms.json"},
            legal_key => "$book_id-terms",
          },
        ],
      },
      "https://hoge/$book_id/terms.json" => {
        json => {type => 'packref', source => {type => 'files'}},
      },
    },
  )->then (sub {
    return $current->run ('pull');
  })->then (sub {
    return $current->run ('legal', additional => [$book_id, '--json'], jsonl => 1);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 0;
      my $item = $r->{jsonl}->[0];
      is 0+@{$item->{legal}}, 2;
      {
        my $l = $item->{legal}->[0];
        is $l->{type}, 'site_terms';
        is $l->{key}, "$book_id-terms";
        is $l->{source_type}, 'site';
        is $l->{source_url}, $terms_url;
        is $l->{is_free}, 'unknown';
      }
      is $item->{legal}->[1]->{type}, 'disclaimer';
    } $current->c;
  });
} n => 8, name => 'terms URL in list page';

Test {
  my $current = shift;
  my $book_id = "book" . int(rand 100000000);
  my $list_url = "https://hoge/books-$book_id";
  return $current->prepare (
    { $book_id => {type => 'drupallist', url => $list_url} },
    {
      $list_url => {text => list_page (''), mime => 'text/html'},
      $current->legal_url_prefix . 'websites.json' => {
        json => [
          {
            url_prefix => "https://hoge/",
            source => {type => 'packref',
                       url => "https://hoge/$book_id/terms.json"},
            legal_key => "$book_id-terms",
          },
        ],
      },
      "https://hoge/$book_id/terms.json" => {
        json => {type => 'packref', source => {type => 'files'}},
      },
    },
  )->then (sub {
    return $current->run ('pull');
  })->then (sub {
    return $current->run ('legal', additional => [$book_id, '--json'], jsonl => 1);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 0;
      my $item = $r->{jsonl}->[0];
      is 0+@{$item->{legal}}, 2;
      {
        my $l = $item->{legal}->[0];
        is $l->{type}, 'site_terms';
        is $l->{key}, "$book_id-terms";
        is $l->{source_type}, 'site_legal';
        is $l->{source_url}, undef;
        is $l->{is_free}, 'unknown';
      }
      is $item->{legal}->[1]->{type}, 'disclaimer';
    } $current->c;
  });
} n => 8, name => 'site legal by URL prefix';

Run;

=head1 LICENSE

Copyright 2026 Wakaba <wakaba@suikawiki.org>.

This library is free software; you can redistribute it and/or modify
it under the same terms as Perl itself.

=cut

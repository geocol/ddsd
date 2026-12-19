use strict;
use warnings;
use Path::Tiny;
use lib glob path (__FILE__)->parent->parent->child ('t_deps/lib');
use Tests;

Test {
  my $current = shift;
  my $key = 'export_packref_' . rand;
  return $current->prepare (
    {
      $key => {
        type => 'packref',
        url => "https://hoge/$key/pack.json",
      },
    },
    {
      "https://hoge/$key/pack.json" => {
        json => {
          type => 'packref',
          source => { type => 'single', url => "https://hoge/$key/file.txt" },
        },
      },
      "https://hoge/$key/file.txt" => {status => 404, text => "not found"},
    },
  )->then (sub {
    return $current->run ('pull');
  })->then (sub {
    my $r = $_[0];
    test {
      isnt $r->{exit_code}, 0;
    } $current->c;
    my $found;
    my $root = $current->app_path(0)->child('local/ddsd/repo/packref');
    $root->visit(sub { $found = 1 if $_->basename eq 'index.json' }, {recurse => 1}) if $root->is_dir;
    test { ok $found, 'index.json exists after fetch failure' } $current->c;
    return $current->run ('export', additional => ['mirrorzip', $key, 'out.zip']);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 12;
    } $current->c;
    return $current->check_files ([
      {path => 'out.zip', is_none => 1},
    ]);
  });
} n => 4, name => 'export fails when packref content file is unavailable';

Run;

=head1 LICENSE

Copyright 2026 Wakaba <wakaba@suikawiki.org>.

This library is free software; you can redistribute it and/or modify
it under the same terms as Perl itself.

=cut

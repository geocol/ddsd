use strict;
use warnings;
use Path::Tiny;
use lib glob path (__FILE__)->parent->parent->child ('t_deps/lib');
use Tests;

sub run_retry_test {
  my ($current, $responses, $expected_count, $expected_exit) = @_;
  my $key = '' . rand;
  my $r2_url = "http://hoge/$key/r2";
  $responses = $responses->($key) if ref $responses eq 'CODE';
  return $current->prepare (
    undef,
    {
      "http://hoge/abc/dataset/" . $key => {
        text => q{<meta name="generator" content="ckan 1.2.3">},
      },
      "http://hoge/abc/api/action/package_show?id=" . $key => {
        json => {
          success => \1,
          result => {
            resources => [
              {id => "r1", url => "http://hoge/" . $key . "/r1"},
              {id => "r2", url => $r2_url},
            ],
          },
        },
      },
      "http://hoge/" . $key . "/r1" => {text => "r1"},
      $r2_url => {responses => $responses},
    },
  )->then (sub {
    return $current->run ('add', additional => ["http://hoge/abc/dataset/" . $key], insecure => 1);
  })->then (sub {
    my $r = $_[0];
    test { is $r->{exit_code}, $expected_exit } $current->c;
    return $current->get_access_count ($r2_url);
  })->then (sub {
    my $count = $_[0];
    test { is $count, $expected_count } $current->c;
  });
} # run_retry_test

sub run_retry_log_test {
  my ($current, $retry_after, $expected) = @_;
  my $key = '' . rand;
  my $r2_url = "http://hoge/$key/r2";
  my $headers = defined $retry_after ? {'retry-after' => $retry_after} : undef;
  return $current->prepare (
    undef,
    {
      "http://hoge/abc/dataset/" . $key => {
        text => q{<meta name="generator" content="ckan 1.2.3">},
      },
      "http://hoge/abc/api/action/package_show?id=" . $key => {
        json => {
          success => \1,
          result => {
            resources => [
              {id => "r1", url => "http://hoge/" . $key . "/r1"},
              {id => "r2", url => $r2_url},
            ],
          },
        },
      },
      "http://hoge/" . $key . "/r1" => {text => "r1"},
      $r2_url => {
        responses => [
          {status => 503, text => '',
           (defined $headers ? (headers => $headers) : ())},
          {text => "r2", mime => 'text/plain'},
        ],
      },
    },
  )->then (sub {
    return $current->run ('add', additional => ["http://hoge/abc/dataset/" . $key],
                          insecure => 1, logs => 1);
  })->then (sub {
    my $r = $_[0];
    test { is $r->{exit_code}, 0 } $current->c;
    my @retry = grep { ($_->{error}->{type} // '') eq 'retry fetch' }
        @{$r->{logs} or []};
    test {
      is 0+@retry, 1;
      my $delay = $retry[0]->{error}->{delay};
      if (ref $expected eq 'ARRAY') {
        ok ($delay >= $expected->[0] and $delay <= $expected->[1],
            "delay $delay");
      } else {
        is $delay, $expected;
      }
    } $current->c;
    return $current->get_access_count ($r2_url);
  })->then (sub {
    my $count = $_[0];
    test { is $count, 2 } $current->c;
  });
} # run_retry_log_test

Test {
  my $current = shift;
  my $key = '' . rand;
  return $current->prepare (
    undef,
    {
      "http://hoge/abc/dataset/" . $key => {
        text => q{<meta name="generator" content="ckan 1.2.3">},
      },
      "http://hoge/abc/api/action/package_show?id=" . $key => {
        json => {
          success => \1,
          result => {
            resources => [
              {id => "r1", url => "http://hoge/" . $key . "/r1"},
              {id => "r2", url => "http://hoge/" . $key . "/r2"},
              {id => "r3", url => "http://hoge/" . $key . "/r3"},
            ],
          },
        },
      },
      "http://hoge/" . $key . "/r1" => {text => "r1"},
      "http://hoge/" . $key . "/r2" => {text => "r2"},
      "http://hoge/" . $key . "/r3" => {text => "r3"},
    },
  )->then (sub {
    return $current->run ('add', additional => ["http://hoge/abc/dataset/" . $key], insecure => 1);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 0;
    } $current->c;
    return $current->check_files ([
      {path => "local/data/$key/index.json", json => sub {
         my $json = shift;
         is $json->{type}, 'datasnapshot';
         is ref $json->{items}, 'HASH';
         is 0+keys %{$json->{items}}, 4;
         ok $json->{items}->{'meta:ckan.json'}->{rev}->{insecure};
         ok $json->{items}->{"file:id:r1"}->{rev}->{insecure};
         ok $json->{items}->{"file:id:r2"}->{rev}->{insecure};
         ok $json->{items}->{"file:id:r3"}->{rev}->{insecure};
       }},
      {path => "local/data/$key/files/r1", text => "r1"},
      {path => "local/data/$key/files/r2", text => "r2"},
      {path => "local/data/$key/files/r3", text => "r3"},
    ]);
  });
} n => 12, name => 'ok';

Test {
  my $current = shift;
  my $key = '' . rand;
  return $current->prepare (
    undef,
    {
      "http://hoge/abc/dataset/" . $key => {
        text => q{<meta name="generator" content="ckan 1.2.3">},
      },
      "http://hoge/abc/api/action/package_show?id=" . $key => {
        json => {
          success => \1,
          result => {
            resources => [
              {id => "r1", url => "http://hoge/" . $key . "/r1"},
              {id => "r2", url => "http://hoge/" . $key . "/r2"},
              {id => "r3", url => "http://hoge/" . $key . "/r3"},
            ],
          },
        },
      },
      "http://hoge/" . $key . "/r1" => {text => "r1"},
      "http://hoge/" . $key . "/r2" => {text => "r2", status => 404},
      "http://hoge/" . $key . "/r3" => {text => "r3"},
    },
  )->then (sub {
    return $current->run ('add', additional => ["http://hoge/abc/dataset/" . $key], insecure => 1);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 12;
    } $current->c;
    return $current->get_access_count ("http://hoge/$key/r2");
  })->then (sub {
    my $count = $_[0];
    ## 404 is not retried.
    test { is $count, 1 } $current->c;
    return $current->check_files ([
      {path => "local/data/$key/index.json", json => sub {
         my $json = shift;
         is $json->{type}, 'datasnapshot';
         is ref $json->{items}, 'HASH';
         is 0+keys %{$json->{items}}, 3;
       }},
      {path => "local/data/$key/files/r1", text => "r1"},
      {path => "local/data/$key/files/r2", is_none => 1},
      {path => "local/data/$key/files/r3", text => "r3"},
      {path => "config/ddsd/packages.json", json => sub {
         my $json = shift;
         my $def = $json->{$key};
         ok $def->{files}->{"file:id:r2"}->{skip};
       }},
    ]);
  });
} n => 9, name => 'has 404';

Test {
  my $current = shift;
  my $key = '' . rand;
  return $current->prepare (
    undef,
    {
      "http://hoge/abc/dataset/" . $key => {
        text => q{<meta name="generator" content="ckan 1.2.3">},
      },
      "http://hoge/abc/api/action/package_show?id=" . $key => {
        json => {
          success => \1,
          result => {
            resources => [
              {id => "r1", url => "http://hoge/" . $key . "/r1"},
              {id => "r2", url => "https://hoge.badserver.test/" . $key . "/r2"},
              {id => "r3", url => "http://hoge/" . $key . "/r3"},
            ],
          },
        },
      },
      "http://hoge/" . $key . "/r1" => {text => "r1"},
      "http://hoge/" . $key . "/r3" => {text => "r3"},
    },
  )->then (sub {
    return $current->run ('add', additional => ["http://hoge/abc/dataset/" . $key], insecure => 1);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 12;
    } $current->c;
    return $current->check_files ([
      {path => "local/data/$key/index.json", json => sub {
         my $json = shift;
         is $json->{type}, 'datasnapshot';
         is ref $json->{items}, 'HASH';
         is 0+keys %{$json->{items}}, 3;
       }},
      {path => "local/data/$key/files/r1", text => "r1"},
      {path => "local/data/$key/files/r2", is_none => 1},
      {path => "local/data/$key/files/r3", text => "r3"},
      {path => "config/ddsd/packages.json", json => sub {
         my $json = shift;
         my $def = $json->{$key};
         ok $def->{files}->{"file:id:r2"}->{skip};
       }},
    ]);
  });
} n => 8, name => 'has network error';

Test {
  my $current = shift;
  my $key = '' . rand;
  return $current->prepare (
    undef,
    {
      "https://hoge/abc/dataset/" . $key => {
        text => q{<meta name="generator" content="ckan 1.2.3">},
      },
      "https://hoge/abc/api/action/package_show?id=" . $key => {
        json => {
          success => \1,
          result => {
            resources => [
              {id => "r1", url => "https://hoge/" . $key . "/r1"},
              {id => "r2", url => "https://hoge.badserver.test/" . $key . "/r2"},
              {id => "r3", url => "https://hoge/" . $key . "/r3"},
            ],
          },
        },
      },
      "https://hoge/" . $key . "/r1" => {text => "r1"},
      "https://hoge/" . $key . "/r3" => {text => "r3"},
    },
  )->then (sub {
    return $current->run ('add', additional => ["https://hoge/abc/dataset/" . $key], insecure => 0, cacert => 1);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 12;
    } $current->c;
    return $current->check_files ([
      {path => "local/data/$key/index.json", json => sub {
         my $json = shift;
         is $json->{type}, 'datasnapshot';
         is ref $json->{items}, 'HASH';
         is 0+keys %{$json->{items}}, 3;
       }},
      {path => "local/data/$key/files/r1", text => "r1"},
      {path => "local/data/$key/files/r2", is_none => 1},
      {path => "local/data/$key/files/r3", text => "r3"},
      {path => "config/ddsd/packages.json", json => sub {
         my $json = shift;
         my $def = $json->{$key};
         ok $def->{files}->{"file:id:r2"}->{skip};
       }},
    ]);
  });
} n => 8, name => 'has network error, HTTPS';

Test {
  my $current = shift;
  my $key = '' . rand;
  return $current->prepare (
    undef,
    {
      "https://hoge/abc/dataset/" . $key => {
        text => q{<meta name="generator" content="ckan 1.2.3">},
      },
      "https://hoge/abc/api/action/package_show?id=" . $key => {
        json => {
          success => \1,
          result => {
            resources => [
              {id => "r1", url => "https://hoge/" . $key . "/r1"},
              {id => "r2", url => "https://hoge/" . $key . "/r2"},
              {id => "r3", url => "https://hoge/" . $key . "/r3"},
            ],
          },
        },
      },
      "https://hoge/" . $key . "/r1" => {text => "r1"},
      "https://hoge/" . $key . "/r2" => {text => "r2"},
      "https://hoge/" . $key . "/r3" => {text => "r3"},
    },
  )->then (sub {
    return $current->run ('add', additional => ["https://hoge/abc/dataset/" . $key], insecure => 0);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 0;
    } $current->c;
    return $current->check_files ([
      {path => "local/data/$key/index.json", json => sub {
         my $json = shift;
         is $json->{type}, 'datasnapshot';
         is ref $json->{items}, 'HASH';
         is 0+keys %{$json->{items}}, 4;
         ok ! $json->{items}->{'meta:ckan.json'}->{rev}->{insecure};
         ok ! $json->{items}->{"file:id:r1"}->{rev}->{insecure};
         ok ! $json->{items}->{"file:id:r2"}->{rev}->{insecure};
         ok ! $json->{items}->{"file:id:r3"}->{rev}->{insecure};
       }},
      {path => "local/data/$key/files/r1", text => "r1"},
      {path => "local/data/$key/files/r2", text => "r2"},
      {path => "local/data/$key/files/r3", text => "r3"},
    ]);
  });
} n => 12, name => 'ok HTTPS';

Test {
  my $current = shift;
  my $key = '' . rand;
  return $current->prepare (
    undef,
    {
      "https://hoge/abc/dataset/" . $key => {
        text => q{<meta name="generator" content="ckan 1.2.3">},
      },
      "https://hoge/abc/api/action/package_show?id=" . $key => {
        json => {
          success => \1,
          result => {
            resources => [
              {id => "r1", url => "https://hoge/" . $key . "/r1"},
              {id => "r2", url => "https://hoge/" . $key . "/r2"},
              {id => "r3", url => "http://hoge/" . $key . "/r3"},
            ],
          },
        },
      },
      "https://hoge/" . $key . "/r1" => {text => "r1"},
      "https://hoge/" . $key . "/r2" => {text => "r2"},
      "http://hoge/" . $key . "/r3" => {text => "r3"},
    },
  )->then (sub {
    return $current->run ('add', additional => ["https://hoge/abc/dataset/" . $key], insecure => 0);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 12;
    } $current->c;
    return $current->check_files ([
      {path => "local/data/$key/index.json", json => sub {
         my $json = shift;
         is $json->{type}, 'datasnapshot';
         is ref $json->{items}, 'HASH';
         is 0+keys %{$json->{items}}, 3;
         ok ! $json->{items}->{'meta:ckan.json'}->{rev}->{insecure};
         ok ! $json->{items}->{"file:id:r1"}->{rev}->{insecure};
         ok ! $json->{items}->{"file:id:r2"}->{rev}->{insecure};
       }},
      {path => "local/data/$key/files/r1", text => "r1"},
      {path => "local/data/$key/files/r2", text => "r2"},
    ]);
  });
} n => 10, name => 'has insecure, no --insecure';

Test {
  my $current = shift;
  my $key = '' . rand;
  return $current->prepare (
    undef,
    {
      "https://hoge/abc/dataset/" . $key => {
        text => q{<meta name="generator" content="ckan 1.2.3">},
      },
      "https://hoge/abc/api/action/package_show?id=" . $key => {
        json => {
          success => \1,
          result => {
            resources => [
              {id => "r1", url => "https://hoge/" . $key . "/r1"},
              {id => "r2", url => "https://hoge/" . $key . "/r2"},
              {id => "r3", url => "http://hoge/" . $key . "/r3"},
            ],
          },
        },
      },
      "https://hoge/" . $key . "/r1" => {text => "r1"},
      "https://hoge/" . $key . "/r2" => {text => "r2"},
      "http://hoge/" . $key . "/r3" => {text => "r3"},
    },
  )->then (sub {
    return $current->run ('add', additional => ["https://hoge/abc/dataset/" . $key], insecure => 1);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 0;
    } $current->c;
    return $current->check_files ([
      {path => "local/data/$key/index.json", json => sub {
         my $json = shift;
         is $json->{type}, 'datasnapshot';
         is ref $json->{items}, 'HASH';
         is 0+keys %{$json->{items}}, 4;
         ok ! $json->{items}->{'meta:ckan.json'}->{rev}->{insecure};
         ok ! $json->{items}->{"file:id:r1"}->{rev}->{insecure};
         ok ! $json->{items}->{"file:id:r2"}->{rev}->{insecure};
         ok $json->{items}->{"file:id:r3"}->{rev}->{insecure};
       }},
      {path => "local/data/$key/files/r1", text => "r1"},
      {path => "local/data/$key/files/r2", text => "r2"},
      {path => "local/data/$key/files/r3", text => "r3"},
    ]);
  });
} n => 12, name => 'has --insecure resource';

Test {
  my $current = shift;
  my $key = '' . rand;
  return $current->prepare (
    undef,
    {
      "https://hoge/abc/dataset/" . $key => {
        text => q{<meta name="generator" content="ckan 1.2.3">},
      },
    },
  )->then (sub {
    return $current->run ('add', additional => ["http://hoge/abc/dataset/" . $key]);
  })->then (sub {
    my $r = $_[0];
    test {
      isnt $r->{exit_code}, 0;
      isnt $r->{exit_code}, 12;
    } $current->c;
    return $current->check_files ([
      {path => "config", is_none => 1},
      {path => "local/data", is_none => 1},
    ]);
  });
} n => 3, name => 'ckan package 404';

Test {
  my $current = shift;
  my $key = '' . rand;
  return $current->prepare (
    undef,
    {
      "https://hoge/abc/dataset/" . $key => {
        text => q{<meta name="generator" content="ckan 1.2.3">},
      },
      "https://hoge/abc/api/action/package_show?id=" . $key => {
        json => {
          success => \1,
          result => {
            resources => [
              {id => "r1", url => "https://hoge/" . $key . "/r1"},
              {id => "r2", url => "https://hoge/" . $key . "/r2"},
              {id => "r3", url => "https://hoge/" . $key . "/r3"},
            ],
          },
        },
      },
      "https://hoge/" . $key . "/r1" => {text => "r1"},
      "https://hoge/" . $key . "/r2" => {text => "r2"},
      "https://hoge/" . $key . "/r3" => {text => "r3"},
    },
  )->then (sub {
    return $current->run ('add', additional => ["https://hoge/abc/dataset/$key#hoge"]);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 0;
    } $current->c;
    return $current->check_files ([
      {path => "local/data/$key/index.json", json => sub {
         my $json = shift;
         is $json->{items}->{'meta:ckan.json'}->{rev}->{url}, "https://hoge/abc/api/action/package_show?id=$key";
         is $json->{items}->{'meta:ckan.json'}->{rev}->{original_url}, "https://hoge/abc/api/action/package_show?id=$key";
       }},
      {path => "local/data/$key/files/r1", text => "r1"},
      {path => "local/data/$key/files/r2", text => "r2"},
      {path => "local/data/$key/files/r3", text => "r3"},
    ]);
  });
} n => 7, name => 'with fragment, ckan';

Test {
  my $current = shift;
  my $key = '' . rand;
  return $current->prepare (
    undef,
    {
      "https://hoge/$key.json" => {
        json => {
          type => 'packref',
          source => {
            type => 'files',
            files => {
              "file:r:r1" => {url => "/$key/r1"},
              "file:r:r2" => {url => "/$key/r2"},
              "file:r:r3" => {url => "/$key/r3"},
            },
          },
        },
      },
      "https://hoge/" . $key . "/r1" => {text => "r1"},
      "https://hoge/" . $key . "/r2" => {text => "r2"},
      "https://hoge/" . $key . "/r3" => {text => "r3"},
    },
  )->then (sub {
    return $current->run ('add', additional => ["https://hoge/$key.json#hoge"]);
  })->then (sub {
    my $r = $_[0];
    test {
      is $r->{exit_code}, 0;
    } $current->c;
    return $current->check_files ([
      {path => "local/data/$key/index.json", json => sub {
         my $json = shift;
         is $json->{items}->{'meta:packref.json'}->{rev}->{url},
            "https://hoge/$key.json";
         is $json->{items}->{'meta:packref.json'}->{rev}->{original_url},
            "https://hoge/$key.json";
       }},
      {path => "local/data/$key/files/r1", text => "r1"},
      {path => "local/data/$key/files/r2", text => "r2"},
      {path => "local/data/$key/files/r3", text => "r3"},
    ]);
  });
} n => 7, name => 'with fragment, packref';

Test {
  my $current = shift;
  my $key = '' . rand;
  my $r2_url = "http://hoge/$key/r2";
  return $current->prepare (
    undef,
    {
      "http://hoge/abc/dataset/" . $key => {
        text => q{<meta name="generator" content="ckan 1.2.3">},
      },
      "http://hoge/abc/api/action/package_show?id=" . $key => {
        json => {
          success => \1,
          result => {
            resources => [
              {id => "r1", url => "http://hoge/" . $key . "/r1"},
              {id => "r2", url => $r2_url},
            ],
          },
        },
      },
      "http://hoge/" . $key . "/r1" => {text => "r1"},
      $r2_url => {
        responses => [
          {status => 503, text => '', headers => {'retry-after' => '0'}},
          {status => 503, text => '', headers => {'retry-after' => '0'}},
          {text => "r2", mime => 'text/plain'},
        ],
      },
    },
  )->then (sub {
    return $current->run ('add', additional => ["http://hoge/abc/dataset/" . $key], insecure => 1);
  })->then (sub {
    my $r = $_[0];
    test { is $r->{exit_code}, 0 } $current->c;
    return $current->get_access_count ($r2_url);
  })->then (sub {
    my $count = $_[0];
    test { is $count, 3 } $current->c;
    return $current->check_files ([
      {path => "local/data/$key/files/r2", text => "r2"},
    ]);
  });
} n => 4, name => 'retry on 503 then success';

Test {
  my $current = shift;
  my $key = '' . rand;
  my $r2_url = "http://hoge/$key/r2";
  return $current->prepare (
    undef,
    {
      "http://hoge/abc/dataset/" . $key => {
        text => q{<meta name="generator" content="ckan 1.2.3">},
      },
      "http://hoge/abc/api/action/package_show?id=" . $key => {
        json => {
          success => \1,
          result => {
            resources => [
              {id => "r1", url => "http://hoge/" . $key . "/r1"},
              {id => "r2", url => $r2_url},
            ],
          },
        },
      },
      "http://hoge/" . $key . "/r1" => {text => "r1"},
      $r2_url => {
        responses => [
          {status => 503, text => '', headers => {'retry-after' => '0'}},
        ],
      },
    },
  )->then (sub {
    return $current->run ('add', additional => ["http://hoge/abc/dataset/" . $key], insecure => 1);
  })->then (sub {
    my $r = $_[0];
    test { is $r->{exit_code}, 12 } $current->c;
    return $current->get_access_count ($r2_url);
  })->then (sub {
    my $count = $_[0];
    ## Initial attempt + 3 retries.
    test { is $count, 4 } $current->c;
  });
} n => 2, name => 'give up after retries';

Test {
  my $current = shift;
  return run_retry_test ($current, [
    {status => 500, text => '', headers => {'retry-after' => '0'}},
    {text => "r2", mime => 'text/plain'},
  ], 2, 0);
} n => 2, name => 'retry on 500';

Test {
  my $current = shift;
  return run_retry_test ($current, [
    {status => 429, text => '', headers => {'retry-after' => '0'}},
    {text => "r2", mime => 'text/plain'},
  ], 2, 0);
} n => 2, name => 'retry on 429';

Test {
  my $current = shift;
  return run_retry_test ($current, [
    {status => 503, text => '', headers => {'retry-after' => '0'}},
    {status => 503, text => '', headers => {'retry-after' => '0'}},
    {status => 404, text => 'not found'},
  ], 3, 12);
} n => 2, name => 'permanent error stops retries';

Test {
  my $current = shift;
  return run_retry_test ($current, sub {
    my $key = shift;
    return [
      {status => 503, text => '', headers => {'retry-after' => '0'}},
      {redirect => "http://hoge/$key/r1"},
    ];
  }, 2, 0);
} n => 2, name => 'retry then redirect';

Test {
  my $current = shift;
  return run_retry_log_test ($current, '0', 0);
} n => 4, name => 'Retry-After 0';

Test {
  my $current = shift;
  return run_retry_log_test ($current, '1', 1);
} n => 4, name => 'Retry-After 1';

Test {
  my $current = shift;
  return run_retry_log_test ($current, 'abc', [0.8, 1.2]);
} n => 4, name => 'bad Retry-After';

Test {
  my $current = shift;
  return run_retry_log_test
      ($current, 'Wed, 21 Oct 2015 07:28:00 GMT', [0.8, 1.2]);
} n => 4, name => 'HTTP-date Retry-After';

Test {
  my $current = shift;
  return run_retry_log_test ($current, '-1', [0.8, 1.2]);
} n => 4, name => 'negative Retry-After';

Test {
  my $current = shift;
  return run_retry_log_test ($current, undef, [0.8, 1.2]);
} n => 4, name => 'no Retry-After';

Run;

=head1 LICENSE

Copyright 2024-2025 Wakaba <wakaba@suikawiki.org>.

This library is free software; you can redistribute it and/or modify
it under the same terms as Perl itself.

=cut

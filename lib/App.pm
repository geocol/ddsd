package App;
use strict;
use warnings;
use Time::HiRes qw(time);
use Web::Encoding;
use Path::Tiny;
use Promise;
use Promised::File;
use Getopt::Long;
use JSON::PS;

use FSStorage;
use RepoSet;
use DataArea;
use JSONLogger;

sub new_from_path ($$) {
  my $self = bless {
    root_path => $_[1]->absolute,
  }, $_[0];
  return $self;
} # new

sub logger ($) { $_[0]->{logger} }
sub temp_storage ($) { $_[0]->{temp_storage} }

sub config_path ($) {
  return $_[0]->{config_path} //= $_[0]->{root_path}->child ('config/ddsd');
} # config_path

sub states_path ($) {
  return $_[0]->{states_path} //= $_[0]->{root_path}->child ('local/ddsd/states');
} # states_path

sub repo_set ($) {
  my $self = $_[0];
  return $self->{repo_set} //= do {
    my $repo_path = $self->{root_path}->child ('local/ddsd/repo');
    RepoSet->new_from_app_and_path ($self, $repo_path);
  };
} # repo_set

sub data_area ($) {
  my $self = $_[0];
  return $self->{data_area} //= do {
    my $data_path = $self->{root_path}->child ('local/data');
    DataArea->new_from_app_and_path ($self, $data_path);
  };
} # data_area

sub ddsd_data_area ($) {
  my $self = $_[0];
  return $self->{ddsd_data_area} //= do {
    my $data_path = defined $ENV{DDSD_DATA_PATH}
        ? path ($ENV{DDSD_DATA_PATH})
        : $self->{root_path}->child ('local/ddsd/data');
    DataArea->new_from_app_and_path ($self, $data_path);
  };
} # ddsd_data_area

sub temp_data_area ($) {
  my $self = $_[0];
  return $self->{temp_data_area} //= do {
    DataArea->new_from_app_and_path ($self, $self->{temp_path});
  };
} # temp_data_area

sub is_new ($$) {
  my ($self, $ts) = @_;
  return $self->{now} - 24*60*60 < $ts;
} # is_new

sub get_legal_json ($$) {
  my $self = $_[0];
  my $path = $self->ddsd_data_area->storage->{path}->child
      ('legal/files', $_[1]);
  my $logger = $self->{logger};
  my $el = {
    path => $path->absolute,
  };
  $logger->info ({
    type => 'open file', format => 'legal json',
    %$el,
  });
  my $file = Promised::File->new_from_path ($path);
  return $file->read_byte_string->then (sub {
    my $json = json_bytes2perl $_[0];
    unless (defined $json) {
      return $logger->throw ({
        type => 'broken file', format => 'legal json',
        %$el,
      });
    }
    $logger->info ({
      type => 'loaded file', format => 'legal json',
      %$el,
    });
    return $json;
  }, sub {
    my $e = $_[0];
    return $logger->throw ({
      type => 'failed to open file', format => 'legal json',
      %$el,
      error => '' . $e,
    });
  });
} # get_legal_json

sub main ($$$$$$$) {
  my ($self, $args, $envs, $out, $err, $in, $start_time) = @_;
  my $sub;
  my $exit = 0;
  my $opts = {};
  return Promise->resolve->then (sub {
    my $inited_time = $self->{now} = time;
    
    my $op = Getopt::Long::Parser->new; # (config => ['pass_through']);
    my $parsed = $op->getoptionsfromarray ($args,
      'cacert=s' => sub {
        $opts->{cacert} = path ($_[1]);
      },
      'insecure' => \$opts->{insecure},
      'json' => \$opts->{json},
      'jsonl' => \$opts->{jsonl},
      'with-source-meta' => \$opts->{with_source_meta},
      'with-item-meta' => \$opts->{with_item_meta},
      'min' => \$opts->{min},
      'repolist' => \$opts->{repolist},
      'skip-if-new' => \$opts->{skip_if_new},
      'all' => \$opts->{all},
      'single-file' => \$opts->{single_file},
      'filter=s' => \$opts->{filter},
      'forced-encoding=s' => \$opts->{forced_encoding},
      'forced-tzoffset=s' => sub { $opts->{forced_tzoffset} = 0+$_[1] },
      'name=s' => \$opts->{name},
      'now=s' => sub { $self->{now} = 0+$_[1] },
      'log-file=s' => sub { $self->{log_file} = $_[1] },
      'help|h' => \$opts->{help},
      'version|v' => \$opts->{version},
    );
    $opts->{name} = decode_web_utf8 $opts->{name} if defined $opts->{name};
    
    if (defined $self->{log_file}) {
      if ($self->{log_file} eq '-') {
        $self->{logger} = JSONLogger->new_from_filehandle ($out);
      } else {
        $self->{logger} = JSONLogger->new_from_path (path ($self->{log_file}));
      }
    } else {
      $self->{logger} = JSONLogger->new_null;
    }
    my $log_written = $self->{logger}->info ({
      type => 'initialized',
      elapsed => $inited_time - $start_time,
      reftime => $self->{now},
    });
    return $self->{logger}->throw ({
      type => 'Bad arguments',
    }) unless $parsed;
    return $log_written->catch (sub {
      my $e = $_[0];
      if (UNIVERSAL::can ($e, 'name') and $e->name eq 'Perl I/O error') {
        die "|$self->{log_file}|: Bad log file: @{[$e->message]}\n";
      } else {
        die $e;
      }
    });
  })->then (sub {
    $self->{temp_path} = $self->{root_path}->child
        ('local/ddsd/tmp', rand)->absolute;
    $self->{temp_storage} = FSStorage->new_from_path ($self->{temp_path});
    $self->{logger}->info ({
      type => 'Set temporary directory',
      path => '' . $self->{temp_path},
    });
    
    $sub = @$args ? shift @$args : '';
    if ($opts->{version}) {
      $sub = 'version';
    }
    if ($opts->{help}) {
      $opts->{help_command} = $sub;
      $sub = 'help';
    }
    $self->{logger}->info ({
      type => 'Start subcommand',
      subcommand => $sub,
    });
     if ($sub eq 'pull') {
       $self->{logger}->throw ({
         type => 'Bad arguments',
         args => $args,
       }) if @$args;
       require PullCommand;
       my $cmd = PullCommand->new_from_app ($self);
       return $cmd->run (
         cacert => $opts->{cacert}, insecure => $opts->{insecure},
         skip_if_new => $opts->{skip_if_new},
       )->then (sub {
         $exit = 12 if $cmd->has_error;
       });
     } elsif ($sub eq 'add') {
       $self->{logger}->throw ({
         type => 'Bad arguments',
         args => $args,
       }) unless @$args == 1;
       my $url_string = decode_web_utf8 $args->[0];
       require AddCommand;
       my $cmd = AddCommand->new_from_app ($self);
       return $cmd->run (
         $url_string,
         min => $opts->{min},
         repolist => $opts->{repolist},
         skip_if_new => $opts->{skip_if_new},
         single_file => $opts->{single_file},
         filter => $opts->{filter},
         name => $opts->{name},
         cacert => $opts->{cacert}, insecure => $opts->{insecure},
         forced_encoding => $opts->{forced_encoding},
         forced_tzoffset => $opts->{forced_tzoffset},
       )->then (sub {
         $exit = 12 if $cmd->has_error;
       });
     } elsif ($sub eq 'use' or $sub eq 'unuse') {
       $self->{logger}->throw ({
         type => 'Bad arguments',
         args => $args,
       }) unless @$args == (($opts->{all} and $sub eq 'use') ? 1 : 2);
       my $data_repo_name = decode_web_utf8 $args->[0];
       my $file_key = defined $args->[1] ? decode_web_utf8 $args->[1] : undef;
       require UseCommand;
       my $cmd = UseCommand->new_from_app ($self);
       return $cmd->run (
         $sub, $data_repo_name, $file_key,
         all => $opts->{all},
         name => $opts->{name},
         skip_if_new => $opts->{skip_if_new},
         cacert => $opts->{cacert}, insecure => $opts->{insecure},
       )->then (sub {
         $exit = 12 if $cmd->has_error;
       });
     } elsif ($sub eq 'freeze') {
       $self->{logger}->throw ({
         type => 'Bad arguments',
         args => $args,
       }) unless @$args == 1;
       my $data_repo_name = decode_web_utf8 $args->[0];
       require FreezeCommand;
       my $cmd = FreezeCommand->new_from_app ($self);
       return $cmd->run ($data_repo_name)->then (sub {
         $exit = 12 if $cmd->has_error;
       });
     } elsif ($sub eq 'ls') {
       my %args;
       if (@$args) {
         $args{data_repo_name} = decode_web_utf8 shift @$args;
       }
       $self->{logger}->throw ({
         type => 'Bad arguments',
         args => $args,
       }) if @$args;
       require LsCommand;
       my $cmd = LsCommand->new_from_app ($self);
       return $cmd->run ($out, %args,
                         jsonl => $opts->{jsonl},
                         with_source_meta => $opts->{with_source_meta},
                         with_item_meta => $opts->{with_item_meta})->then (sub {
         $exit = 12 if $cmd->has_error;
       });
     } elsif ($sub eq 'legal') {
       $self->{logger}->throw ({
         type => 'Bad arguments',
         args => $args,
       }) unless @$args == 1;
       my $data_repo_name = decode_web_utf8 $args->[0];
       require LegalCommand;
       my $cmd = LegalCommand->new_from_app ($self);
       return $cmd->run ($out, $data_repo_name, json => $opts->{json})->then (sub {
         $exit = 12 if $cmd->has_error;
       });
     } elsif ($sub eq 'export') {
       $self->{logger}->throw ({
         type => 'Bad arguments',
         args => $args,
       }) unless @$args == 3;
       my $data_repo_name = decode_web_utf8 $args->[1];
       my $out_file_name = decode_web_utf8 $args->[2];
       require ExportCommand;
       my $cmd = ExportCommand->new_from_app ($self);
       return $cmd->run ($args->[0], $data_repo_name, $out_file_name, $out)->then (sub {
         if ($cmd->fatal_error) {
           $exit = 1;
         } elsif ($cmd->has_error) {
           $exit = 12;
         }
       });
     } elsif ($sub eq 'help') {
       if (not defined $opts->{help_command} and @$args) {
         $opts->{help_command} = shift @$args;
       }
       require HelpCommand;
       my $cmd = HelpCommand->new_from_app ($self);
       return $cmd->run ($out, $opts->{help_command} // '');
     } elsif ($sub eq 'version') {
       require HelpCommand;
       my $cmd = HelpCommand->new_from_app ($self);
       return $cmd->run_version ($out, json => $opts->{json});
     } else {
       $self->{logger}->info ({
         type => 'bad subcommand',
         subcommand => $sub,
       });
       require HelpCommand;
       my $cmd = HelpCommand->new_from_app ($self);
       return $cmd->run ($out, '')->then (sub { $exit = 1 });
     }
  })->then (sub {
    $self->{logger}->info ({
      type => 'completed subcommand',
      subcommand => $sub,
    });
    $self->{logger}->message_completed ($exit);
    return $exit;
  });
} # main

sub cleanup ($) {
  my $self = $_[0];
  return Promise->resolve->then (sub {
    return unless defined $self->{temp_path};
    
    $self->{logger}->info ({
      type => 'Remove temporary files',
      path => '' . $self->{temp_path},
    });
    return Promised::File->new_from_path ($self->{temp_path})->remove_tree->catch (sub { });
  })->then (sub {
    return Promise->all ([
      (defined $self->{logger} ? (delete $self->{logger})->close : undef),
      delete $self->{repo_set},
      delete $self->{data_area},
      delete $self->{ddsd_data_area},
      delete $self->{temp_data_area},
    ]);
  });
} # cleanup

package App::NumberString;
## Wrap a number represented as a PV of an SV such that any numeric
## operations on it does not generate IV, UV, or NV; otherwise, when
## PV is converted to a number by Perl, the numeric value could be
## ronded and the rounded value would be used upon JSON serialization.

sub new ($$) { bless {pv => $_[1]}, $_[0] }

use overload
  '0+' => sub {
    my $copy = $_[0]->{pv};
    return 0 + $copy;
  },
  '""' => sub { "$_[0]->{pv}" },
  fallback => 1;

sub TO_JSON ($) { $_[0]->{pv} }

package App::Error;
use overload '""' => 'stringify',
    fallback => 1;

sub new ($$) {
  my $self = bless $_[1], $_[0];
} # new

sub stringify ($) {
  my $self = $_[0];
  my $error = $self->{error};
  my $msg = $error->{type};
  if (defined $error->{detail}) {
    $msg .= " ($error->{detail})";
  }
  if (defined $error->{format}) {
    $msg .= " ($error->{format})";
  }
  if (defined $error->{path}) {
    $msg .= ", path |$error->{path}|";
  }
  if (defined $error->{url}) {
    $msg .= ", URL <$error->{url}>";
  } elsif (defined $error->{source} and defined $error->{source}->{url}) {
    $msg .= ", URL <$error->{source}->{url}>";
  }
  if (defined $error->{status}) {
    $msg .= ", status " . $error->{status};
  }
  if (defined $error->{mime}) {
    $msg .= ", MIME type |" . $error->{mime} . "|";
  }
  if (defined $error->{key}) {
    $msg .= ', key "'.$error->{key}.'"';
  }
  if (defined $error->{value}) {
    $msg .= ', value "'.$error->{value}.'"';
  }
  my $m = sprintf "[%s] (%s) %s\n",
      (scalar gmtime $self->{time}),
      $self->{level},
      $msg;
  if (defined $error->{error_message}) {
    $m .= "  " . $error->{error_message} . "\n";
  }
  return $m;
} # stringify

1;

=head1 LICENSE

Copyright 2024-2026 Wakaba <wakaba@suikawiki.org>.

This library is free software; you can redistribute it and/or modify
it under the same terms as Perl itself.

=cut

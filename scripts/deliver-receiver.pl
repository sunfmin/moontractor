#!/usr/bin/perl
# A labelled receiver fixture for scripts/deliver-rex-proof.sh: it stands in
# for an agent client in front in its Rex block, never a real one.
#
#   deliver-receiver.pl ENGINE CONVERSATION OUT HOME
#
# It shows CONVERSATION the client's own way: for claude-code, HOME's
# sessions/<its pid>.json names it; for agy, it holds HOME's
# conversations/<it>.db open; for codex, nothing here (the proof's rex
# wrapper answers Codex's title, simulated). Its terminal is raw, with
# bracketed paste on, and every byte typed into it is appended to OUT.
# OUT.busy makes it print a line every 0.1 s, as a working agent does.
# SIGUSR1 switches it to the conversation OUT.switch names (`/clear`, a
# resume of another). CREATE, when set, is a command line it runs once it
# shows its conversation, as a client in front runs a tool. As a simulated agent it answers when OUT.answer holds
# a report: for the last turn typed to it, `$MT --db $DB runner answer ID
# --turn N --report REPORT`, run here, in its block, its exit code and
# answer appended to OUT.answers.
use strict;
use warnings;
use IO::Handle;
use IO::Select;
my ($engine, $conversation, $out, $home) = @ARGV;
my $held;
sub show {
    my ($c) = @_;
    if ($engine eq 'claude-code') {
        mkdir "$home/sessions";
        open my $f, '>', "$home/sessions/$$.json" or die $!;
        print $f qq({"pid":$$,"sessionId":"$c","kind":"interactive"});
        close $f;
    } elsif ($engine eq 'agy') {
        close $held if $held;
        mkdir "$home/conversations";
        open $held, '>>', "$home/conversations/$c.db" or die $!;
    }
    $conversation = $c;
}
show($conversation);
# What a client in front runs from its tool: CREATE, a command line.
system('/bin/sh', '-c', $ENV{CREATE}) if $ENV{CREATE};
my $switch = 0;
$SIG{USR1} = sub { $switch = 1 };
system('stty', 'raw', '-echo');
STDOUT->autoflush(1);
print "\e[?2004h";
my $sel = IO::Select->new(\*STDIN);
my ($id, $turn) = ('', '');
my $seen = '';
open my $log, '>>', $out or die $!;
$log->autoflush(1);
while (1) {
    if ($switch) {
        $switch = 0;
        open my $f, '<', "$out.switch" or die $!;
        my $c = <$f>;
        chomp $c;
        show($c);
    }
    if ($sel->can_read(0.1)) {
        my $n = sysread(STDIN, my $buf, 65536);
        last unless $n;
        print $log $buf;
        $seen .= $buf;
        while ($seen =~ /turn (\S+) --turn (\d+)/g) { ($id, $turn) = ($1, $2) }
        $seen = substr($seen, -4096);
    }
    print "working\r\n" if -e "$out.busy";
    if (-e "$out.answer" && $turn ne '') {
        open my $f, '<', "$out.answer" or die $!;
        local $/;
        my $report = <$f>;
        unlink "$out.answer";
        open my $p, '-|', $ENV{MT}, '--db', $ENV{DB}, 'runner', 'answer', $id,
          '--turn', $turn, '--report', $report or die $!;
        my $said = do { local $/; <$p> };
        close $p;
        open my $a, '>>', "$out.answers" or die $!;
        print $a ($? >> 8), " $said\n";
        close $a;
    }
}

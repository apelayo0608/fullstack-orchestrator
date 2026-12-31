#!/usr/bin/env bash
# Show a project's progress from .orchestrator/plan.md: percent complete, what is running,
# what is blocked, the remaining tasks and which one can start next. Read-only.
#
# Usage: status.sh [DIR] [--repo DIR] [--plan FILE] [--all]
#        fullstack-orchestrator status [DIR] [--all]
#
#   DIR, --repo  Any path inside the target git repo (default: current directory).
#   --plan       Another plan file, e.g. an archived .orchestrator/plan-v1.md.
#   --all        List finished and dropped tasks too.
#
# Every table in the plan with an "id" and a "status" column counts, and so do task rows added
# later without a header. Statuses are read by
# their first word, so "done (landed)" is done:
#   done      done, complete, landed, merged, shipped, pushed
#   dropped   cancelled, dropped, skipped, superseded, merged into Txx (left out of the percentage)
#   blocked   blocked, hold, paused, waiting, escalated
#   to do     todo, pending, planned, not started, empty
#   active    anything else (active, in progress, review ...)
# Percent complete = done / (all tasks - dropped), rounded down.
set -euo pipefail
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/lib.sh"

repo="" plan="" all=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo) repo=${2:?}; shift 2 ;;
    --plan) plan=${2:?}; shift 2 ;;
    --all) all=1; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) die "unknown argument: $1 (see --help)" ;;
    *) [[ -z $repo ]] || die "unexpected argument: $1"; repo=$1; shift ;;
  esac
done
repo="${repo:-.}"
[[ -d $repo ]] || die "no such directory: $repo"
# Projects without git can't have been delegated yet, but may already have a plan.
if git -C "$repo" rev-parse --show-toplevel >/dev/null 2>&1; then repo="$(main_root "$repo")"; else repo="$(cd "$repo" && pwd -P)"; fi
orch="$repo/.orchestrator"
if [[ -z $plan ]]; then
  plan="$orch/plan.md"
  if [[ ! -f $plan ]]; then
    echo "No plan yet: $plan does not exist. Describe the work to the orchestrator to create one."
    exit 0
  fi
fi
[[ -f $plan ]] || die "plan not found: $plan"
require_cmd perl

perl - "$plan" "$orch" "$all" <<'PERL'
use strict; use warnings; use utf8;
use open qw(:std :encoding(UTF-8));
my ($plan, $orch, $all) = @ARGV;
my (@tasks, %by, $title, $design, %col, $n, %last, $last_n);

sub trim { my $s = shift // ''; $s =~ s/^\s+|\s+$//g; $s }
sub plain { my $s = trim(shift); $s =~ s/[*`~]//g; trim($s) }
sub class_of {
  my $s = lc shift;
  return 'dropped' if $s =~ /^(cancel|dropped|skipped|superseded|obsolete|won'?t|merged into)/;
  return 'done'    if $s =~ /^(done|completed?|finished|landed|merged|shipped|pushed)\b/;
  return 'blocked' if $s =~ /^(blocked|(on[ -])?hold|paused|waiting|escalated)\b/;
  return 'todo'    if $s =~ /^(-*$|to[ -]?do\b|pending\b|planned\b|not started\b|queued\b)/;
  return 'active';
}
sub slurp { my $f = shift; open(my $h, '<', $f) or return ''; local $/; my $t = <$h>; close $h; $t // '' }

open(my $fh, '<', $plan) or die "error: cannot read $plan: $!\n";
while (my $l = <$fh>) {
  $l =~ s/\r?\n$//;
  $title //= trim($1) if $l =~ /^#\s+(.*)/;
  $design //= $1 if $l =~ /^Design:.*\(approved:\s*(\w+)/i;
  if ($l !~ /^\s*\|/) { %col = (); next; }
  (my $row = trim($l)) =~ s/\\\|/\x{1}/g;
  $row =~ s/^\|//; $row =~ s/\|$//;
  my @c = map { s/\x{1}/|/g; trim($_) } split /\|/, $row, -1;
  # Task rows appended later without a header use the columns of the last task table.
  if (!%col && %last && @c >= $last_n && plain($c[$last{id}]) =~ /^[A-Za-z]+\d+[A-Za-z0-9_-]*$/) { %col = %last; $n = $last_n }
  if (!%col) {
    my %h; $h{lc plain($c[$_])} //= $_ for 0 .. $#c;
    %col = (%h, ok => (exists $h{id} && exists $h{status}) ? 1 : 0);
    $n = @c;
    if ($col{ok}) { %last = %col; $last_n = $n }
    next;
  }
  next if !$col{ok} || !grep { !/^:?-*:?$/ } @c;
  # An unescaped "|" in a title adds cells: join the surplus back into the title.
  if (@c > $n && exists $col{title}) {
    my $t = $col{title}; my $x = @c - $n;
    splice @c, $t, $x + 1, join(' | ', @c[$t .. $t + $x]);
  }
  my %t = map { $_ => plain($c[$col{$_}] // '') } grep { exists $col{$_} } qw(id title depends risk status rounds verdict);
  next if $t{id} eq '' || $t{id} =~ /^</;
  $t{$_} //= '' for qw(title depends risk);
  $t{class} = class_of($t{status});
  push @tasks, \%t; $by{lc $t{id}} = \%t;
}
close $fh;

$title = 'Plan' if !defined $title;
$title =~ s/^Plan:\s*//i;
if (!@tasks) { print "$title\nThe plan has no task table yet ($plan).\n"; exit 0 }

for my $t (@tasks) {
  my @note;
  if ($t->{id} =~ /^[A-Za-z0-9][A-Za-z0-9_-]*$/ && $t->{class} !~ /^(done|dropped)$/) {
    # <task>.active holds "develop|review <pid>" while a delegate script runs.
    if (slurp("$orch/sessions/$t->{id}.active") =~ /^(\w+) (\d+)/ && (kill(0, $2) || $!{EPERM})) {
      $t->{class} = 'active'; push @note, $1 eq 'review' ? 'reviewer running now' : 'developer running now';
    } elsif ($t->{class} eq 'todo' && -e "$orch/sessions/$t->{id}.started") { push @note, 'has an earlier developer run' }
    push @note, "checks $1" if slurp("$orch/checks/$t->{id}.last") =~ /^(PASS|FAIL)/;
    my $r = 0; $r++ while -e "$orch/reviews/$t->{id}-r" . ($r + 1) . '.md';
    push @note, "review r$r $1" if $r && slurp("$orch/reviews/$t->{id}-r$r.md") =~ /^## REVIEW VERDICT:\s*(\w+)/m;
  }
  $t->{note} = \@note;
}
my @ready;
for my $t (grep { $_->{class} eq 'todo' } @tasks) {
  my (%seen, @wait);
  for my $id ($t->{depends} =~ /[A-Za-z0-9][A-Za-z0-9_-]*/g) {
    my $d = $by{lc $id} or next;
    next if $d == $t || $seen{lc $id}++ || $d->{class} =~ /^(done|dropped)$/;
    push @wait, $d->{id};
  }
  push @wait, 'design approval' if $t->{depends} =~ /approved/i && lc($design // '') eq 'no';
  if (@wait) { unshift @{$t->{note}}, 'waits for ' . join(', ', @wait) }
  else { unshift @{$t->{note}}, 'ready'; push @ready, $t->{id} }
}

my %g; push @{$g{$_->{class}}}, $_ for @tasks;
my %k = map { $_ => scalar @{$g{$_} || []} } qw(done active blocked todo dropped);
my $total = @tasks - $k{dropped};
my $pct = $total ? int(100 * $k{done} / $total) : 100;
my $full = int($pct / 5);
print "$title\n";
print '[' . ('#' x $full) . ('-' x (20 - $full)) . "] $pct% complete\n";
my $left = $total - $k{done};
print "$k{done} of $total tasks done, $left remaining";
my @d = map { "$k{$_->[0]} $_->[1]" } grep { $k{$_->[0]} } (['active', 'in progress'], ['blocked', 'blocked'], ['todo', 'to do']);
print ' (' . join(', ', @d) . ')' if @d;
print "; $k{dropped} dropped, not counted" if $k{dropped};
print "\n";

my $w = 0; for (@tasks) { $w = length $_->{id} if length $_->{id} > $w }
sub cut { my ($s, $m) = @_; length $s > $m ? substr($s, 0, $m - 1) . '…' : $s }
sub section {
  my ($c, $name) = @_;
  return unless $k{$c};
  print "\n$name ($k{$c})\n";
  for my $t (@{$g{$c}}) {
    my @n = @{$t->{note}};
    unshift @n, cut($t->{status}, 40) if $c =~ /^(active|blocked|dropped)$/ && $t->{status} ne '';
    unshift @n, "risk $t->{risk}" if $t->{risk} ne '' && $c !~ /^(done|dropped)$/;
    printf "  %-*s  %s%s\n", $w, $t->{id}, cut($t->{title}, 70), @n ? '  [' . join('; ', @n) . ']' : '';
  }
}
section('active', 'In progress'); section('blocked', 'Blocked'); section('todo', 'To do');
if ($all) { section('done', 'Done'); section('dropped', 'Dropped') }
print "\n";
if (!$left) { print "All tasks are done.\n" }
elsif (@ready) { print 'Can start now: ' . join(', ', @ready) . "\n" }
else { print "Nothing new can start until the tasks above move forward.\n" }
PERL

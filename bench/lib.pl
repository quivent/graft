# Shared harness. Every arm probes its command once and refuses to time
# anything that fails to exec — the bug that invalidated the first three
# rounds of these measurements.
use Time::HiRes qw(time);

sub kid {
    my @c = @_;
    my $p = fork();
    if (!$p) {
        # stdin MUST be redirected: a leaf that reads stdin otherwise hangs
        open(STDIN,  "</dev/null");
        open(STDOUT, ">/dev/null");
        open(STDERR, ">/dev/null");
        exec(@c) or exit 77;
    }
    waitpid($p, 0);
    # note: $? >> 8 is 0 for a signal-killed process; the signal is $? & 127
    return { code => $? >> 8, sig => $? & 127 };
}

sub bench {
    my ($n, $label, @cmd) = @_;
    my $probe = kid(@cmd);
    if ($probe->{code} == 77) { printf("  %-46s  NOT FOUND\n", $label); return }
    if ($probe->{sig})        { printf("  %-46s  KILLED (sig %d)\n", $label, $probe->{sig}); return }
    my $t = time;
    kid(@cmd) for 1 .. $n;
    printf("  %-46s %8.2f ms\n", $label, (time - $t) * 1000 / $n);
}

sub bench_fork_only {
    my $n = shift;
    my $t = time;
    for (1 .. $n) { my $p = fork(); exit 0 if !$p; waitpid($p, 0) }
    printf("  %-46s %8.2f ms\n", "fork+exit, no image loaded", (time - $t) * 1000 / $n);
}
1;

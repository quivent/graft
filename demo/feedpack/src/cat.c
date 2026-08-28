/* feed animal cat --count=N --days=N --quantity=N */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static long opt(int argc, char **argv, const char *name, long dflt) {
    size_t n = strlen(name);
    for (int i = 1; i < argc; i++)
        if (!strncmp(argv[i], name, n) && argv[i][n] == '=')
            return strtol(argv[i] + n + 1, 0, 10);
    return dflt;
}

int cmd_main(int argc, char **argv) {
    long count = opt(argc, argv, "--count", 1);
    long days  = opt(argc, argv, "--days", 1);
    long qty   = opt(argc, argv, "--quantity", 1);
    printf("fed %ld cat%s %ld unit%s/day for %ld day%s = %ld total\n",
           count, count == 1 ? "" : "s", qty, qty == 1 ? "" : "s",
           days, days == 1 ? "" : "s", count * days * qty);
    return 0;
}

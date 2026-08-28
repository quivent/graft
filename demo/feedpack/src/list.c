/* feed list — a command whose whole job is to print a list is still a binary */
#include <stdio.h>
int cmd_main(int argc, char **argv) {
    (void)argc; (void)argv;
    static const char *animals[] = { "dog", "cat" };
    for (unsigned i = 0; i < sizeof animals / sizeof *animals; i++)
        printf("%s\n", animals[i]);
    return 0;
}

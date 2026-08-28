/* Compare looking up one command among 500.
 *   A) what graftd does now: linear strncmp scan over tab-separated text
 *   B) a compiled node: open-addressed hash table + deduped raw-byte hashes */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <time.h>

#define N 500
static char text[262144]; static long tlen;
static unsigned long sink;

/* ---- A: current format ---- */
static int scan_text(const char *name){
    int nl=strlen(name);
    for(const char*l=text;l&&*l;){ const char*nx=strchr(l,'\n');
        if(!strncmp(l,"leaf\t",5)){ const char*n=l+5;
            if(!strncmp(n,name,nl)&&n[nl]=='\t') return 1; }
        l=nx?nx+1:0; }
    return 0;
}

/* ---- B: compiled node ---- */
#define SLOTS 1024                       /* next pow2 above 500 */
typedef struct { uint32_t name_off; uint16_t obj_idx; uint8_t kind; uint8_t used; } Slot;
static Slot  table[SLOTS];               /* 8 KB  */
static uint8_t objs[16][32];             /* deduped raw 32-byte hashes */
static char  names[N*12];                /* name blob */
static int   nobjs;

static uint32_t fnv(const char *s){ uint32_t h=2166136261u;
    while(*s){ h^=(uint8_t)*s++; h*=16777619u; } return h; }

static void put(const char *name,int obj){
    uint32_t i=fnv(name)&(SLOTS-1);
    while(table[i].used) i=(i+1)&(SLOTS-1);
    static uint32_t off=0;
    uint32_t here=off; strcpy(names+off,name); off+=strlen(name)+1;
    table[i]=(Slot){here,(uint16_t)obj,1,1};
}
static int probe(const char *name){
    uint32_t i=fnv(name)&(SLOTS-1);
    while(table[i].used){
        if(!strcmp(names+table[i].name_off,name)) return 1;
        i=(i+1)&(SLOTS-1); }
    return 0;
}

static double us(void){ struct timespec t; clock_gettime(CLOCK_MONOTONIC,&t);
    return t.tv_sec*1e6+t.tv_nsec/1e3; }

int main(void){
    /* build the text form exactly as graft stores it today */
    char *p=text; p+=sprintf(p,"graft-manifest\t1\ndesc\tFive hundred commands\n");
    const char *H="b3:4af661b80005dc74dc4a2c3bce2ffd35d0dba8d797d01ed832949baa342bbecd";
    for(int i=1;i<=N;i++)
        p+=sprintf(p,"leaf\tcmd-%03d\t%s\t33480\tSynthetic command number %d for scale testing\n",i,H,i);
    tlen=p-text;
    /* build the compiled form: every leaf shares one hash, stored once */
    memset(objs[0],0xAB,32); nobjs=1;
    char nm[16]; for(int i=1;i<=N;i++){ sprintf(nm,"cmd-%03d",i); put(nm,0); }

    size_t compiled = sizeof(table) + (size_t)nobjs*32 + N*12;
    printf("  text manifest        %8ld bytes   %3ld B/cmd\n",tlen,tlen/N);
    printf("  compiled node        %8zu bytes   %3zu B/cmd   (table %zu KB + %d hash + names)\n",
           compiled,compiled/N,sizeof(table)/1024,nobjs);
    printf("  Apple M-series L1d is 64-128 KB per core\n\n");

    int R=300000; double t;
    const char *targets[3]={"cmd-001","cmd-250","cmd-500"};
    for(int k=0;k<3;k++){
        t=us(); for(int i=0;i<R;i++) sink+=scan_text(targets[k]);
        double a=(us()-t)/R*1000;
        t=us(); for(int i=0;i<R;i++) sink+=probe(targets[k]);
        double b=(us()-t)/R*1000;
        printf("  lookup %-8s  linear scan %8.1f ns   hash probe %6.1f ns   %5.1fx\n",
               targets[k],a,b,a/b);
    }
    fprintf(stderr,"(sink %lu)\n",sink);
    return 0;
}

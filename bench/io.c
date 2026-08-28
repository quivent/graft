/* Measure ONLY the namespace resolution: HEAD -> commit -> 4 manifests.
 * No fork, no exec. Warm page cache, which is the realistic case for a CLI. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <time.h>

static char home[512], path[1024], buf[65536];
static unsigned long sink;

static void obj(const char *hash){ const char*h=strncmp(hash,"b3:",3)?hash:hash+3;
    snprintf(path,sizeof path,"%s/objects/%c%c/%s",home,h[0],h[1],h+2); }

/* pull field idx (tab separated) out of line */
static int fld(const char*l,int i,char*o,int c){const char*p=l;
    for(int k=0;k<i;k++){p=strchr(p,'\t'); if(!p)return 0; p++;}
    const char*e=p; while(*e&&*e!='\t'&&*e!='\n')e++;
    int n=e-p; if(n>=c)return 0; memcpy(o,p,n); o[n]=0; return 1; }

static int find(const char*m,const char*name,char*out){ int nl=strlen(name);
    for(const char*l=m;l&&*l;){ const char*nx=strchr(l,'\n'); int k=0;
        if(!strncmp(l,"leaf\t",5))k=1; else if(!strncmp(l,"node\t",5))k=2;
        if(k){const char*n=l+5; if(!strncmp(n,name,nl)&&n[nl]=='\t'){fld(l,2,out,96);return k;}}
        l=nx?nx+1:0;} return 0; }

/* ---- arm A: open/read/close ---- */
static long rd(const char*f){int fd=open(f,O_RDONLY); if(fd<0)return -1;
    long n=read(fd,buf,sizeof buf-1); close(fd); if(n<0)n=0; buf[n]=0; return n;}

static void resolve_read(char**argv,int argc){ char h[96];
    snprintf(path,sizeof path,"%s/HEAD",home); rd(path);
    for(char*p=buf;*p;p++) if(*p=='\n'){*p=0;break;} snprintf(h,sizeof h,"%s",buf);
    obj(h); rd(path); char*r=strstr(buf,"\nroot\t"); fld(r+1,1,h,sizeof h);
    for(int i=0;i<argc;i++){ obj(h); rd(path);
        int k=find(buf,argv[i],h); sink+=k; if(k==1)break; } sink+=h[3]; }

/* ---- arm B: open/fstat/mmap/munmap/close ---- */
static const char* mp(const char*f,size_t*len,int*fd){ *fd=open(f,O_RDONLY); if(*fd<0)return 0;
    struct stat st; fstat(*fd,&st); *len=st.st_size;
    void*m=mmap(0,*len?*len:1,PROT_READ,MAP_PRIVATE,*fd,0);
    if(m==MAP_FAILED){close(*fd);return 0;} return m; }

static void resolve_mmap(char**argv,int argc){ char h[96]; size_t L; int fd; const char*m;
    snprintf(path,sizeof path,"%s/HEAD",home);
    m=mp(path,&L,&fd); if(!m)return; { size_t n=L<95?L:95; memcpy(h,m,n); h[n]=0;
        for(char*p=h;*p;p++) if(*p=='\n'){*p=0;break;} } munmap((void*)m,L?L:1); close(fd);
    obj(h); m=mp(path,&L,&fd); if(!m)return;
    { memcpy(buf,m,L); buf[L]=0; } munmap((void*)m,L?L:1); close(fd);
    char*r=strstr(buf,"\nroot\t"); fld(r+1,1,h,sizeof h);
    for(int i=0;i<argc;i++){ obj(h); m=mp(path,&L,&fd); if(!m)return;
        int k=find(m,argv[i],h); munmap((void*)m,L?L:1); close(fd);
        sink+=k; if(k==1)break; } sink+=h[3]; }

/* ---- arm C: one packed file, single read ----
   Built here rather than assumed to exist: an absent control silently times a
   failed open() and reports a spectacular, meaningless number. */
static void build_packed(void){
    char out[262144]; long n=0;
    snprintf(path,sizeof path,"%s/HEAD",home);
    long k=rd(path); if(k<0){ fprintf(stderr,"no HEAD under %s\n",home); exit(1); }
    memcpy(out+n,buf,k); n+=k;
    char h[96]; for(char*p=buf;*p;p++) if(*p=='\n'){*p=0;break;}
    snprintf(h,sizeof h,"%s",buf);
    obj(h); k=rd(path); memcpy(out+n,buf,k); n+=k;
    char *r=strstr(buf,"\nroot\t"); fld(r+1,1,h,sizeof h);
    char *p[4]={"tools","text","case","upper"};
    for(int i=0;i<4;i++){ obj(h); k=rd(path); if(k<0) break;
        memcpy(out+n,buf,k); n+=k;
        char hh[96]; if(!find(buf,p[i],hh)) break; snprintf(h,sizeof h,"%s",hh); }
    snprintf(path,sizeof path,"%s/packed",home);
    int fd=open(path,O_WRONLY|O_CREAT|O_TRUNC,0644);
    if(fd<0){ perror("packed"); exit(1); }
    if(write(fd,out,n)!=n){ perror("packed write"); exit(1); }
    close(fd);
    printf("  (packed control built: %ld bytes)\n",n);
}
static void resolve_packed(void){ snprintf(path,sizeof path,"%s/packed",home);
    long n=rd(path);
    if(n<0){ fprintf(stderr,"packed control missing\n"); exit(1); }
    sink+=buf[n/2]; }

static double now(void){ struct timespec t; clock_gettime(CLOCK_MONOTONIC,&t);
    return t.tv_sec*1e6 + t.tv_nsec/1e3; }

int main(int argc,char**argv){ (void)argc;
    snprintf(home,sizeof home,"%s",getenv("GRAFT_HOME"));
    char *p[4]={"tools","text","case","upper"};
    int N=200000; double t;
    build_packed();   /* must precede any resolve_packed() call */
    for(int i=0;i<1000;i++){resolve_read(p,4);resolve_mmap(p,4);resolve_packed();} /* warm */
    t=now(); for(int i=0;i<N;i++) resolve_read(p,4);
    printf("  read()  6 files, full resolution   %8.2f us\n",(now()-t)/N);
    t=now(); for(int i=0;i<N;i++) resolve_mmap(p,4);
    printf("  mmap()  6 files, full resolution   %8.2f us\n",(now()-t)/N);
    t=now(); for(int i=0;i<N;i++) resolve_packed();
    printf("  read()  1 packed file              %8.2f us\n",(now()-t)/N);
    fprintf(stderr,"(sink %lu)\n",sink); return 0; }

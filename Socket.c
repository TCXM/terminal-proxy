#include "Socket.h"
#include <sys/socket.h>
#include <arpa/inet.h>
#include <netdb.h>
#include <poll.h>
#include <stdio.h>
#include <errno.h>
#include <fcntl.h>
#include <unistd.h>
#include <stdlib.h>

int activated_fd(void) {
    int *fds=NULL; size_t n=0;
    if(launch_activate_socket("HTTP",&fds,&n) || n!=1) return -1;
    int fd=fds[0];free(fds);
    if(fcntl(fd,F_SETFL,O_NONBLOCK)<0) return -1;
    return fd;
}

int setup_fd(int fd) {
    int one=1;
    struct timeval t={12,0};
    setsockopt(fd,SOL_SOCKET,SO_NOSIGPIPE,&one,sizeof one);
    setsockopt(fd,SOL_SOCKET,SO_RCVTIMEO,&t,sizeof t);
    setsockopt(fd,SOL_SOCKET,SO_SNDTIMEO,&t,sizeof t);
    return fcntl(fd,F_SETFL,0);
}
int dial_peer(const char *host, uint16_t port) {
    struct addrinfo hints={.ai_socktype=SOCK_STREAM}, *list=NULL;
    char service[8];
    snprintf(service,sizeof service,"%u",port);
    if(getaddrinfo(host,service,&hints,&list)) return -1;
    int result=-1, attempts=0;
    for(struct addrinfo *p=list;p && attempts<6;p=p->ai_next) {
        if(p->ai_family!=AF_INET && p->ai_family!=AF_INET6) continue;
        if(port==3128 && p->ai_family==AF_INET &&
           (ntohl(((struct sockaddr_in*)p->ai_addr)->sin_addr.s_addr)>>24)==127) continue;
        int fd=socket(p->ai_family,SOCK_STREAM,0);
        if(fd<0) continue;
        attempts++;
        fcntl(fd,F_SETFL,O_NONBLOCK);
        int ok=connect(fd,p->ai_addr,p->ai_addrlen)==0;
        if(!ok && errno==EINPROGRESS) {
            struct pollfd q={fd,POLLOUT,0};
            int err=0; socklen_t n=sizeof err;
            ok=poll(&q,1,3000)>0 && !getsockopt(fd,SOL_SOCKET,SO_ERROR,&err,&n) && !err;
        }
        if(ok && !setup_fd(fd)) {result=fd;break;}
        close(fd);
    }
    freeaddrinfo(list);
    return result;
}
int send_all(int fd,const void *bytes,size_t count) {
    const char *p=bytes;
    while(count) {
        ssize_t w=send(fd,p,count,0);
        if(w<0 && errno==EINTR) continue;
        if(w<=0) return -1;
        p+=w;count-=w;
    }
    return 0;
}
// One bounded buffer per direction. Preserve TCP half-closes and backpressure.
void relay_pair(int a,int b,int upload) {
    struct pollfd p[2]={{a,0,0},{b,0,0}};
    char buf[2][16384];
    int start[2]={0}, end[2]={0}, eof[2]={!upload,0};
    for(int i=0;i<2;i++) fcntl(p[i].fd,F_SETFL,O_NONBLOCK);
    for(;;) {
        for(int i=0;i<2;i++) {
            p[i].events=(!eof[i] && !end[i]?POLLIN:0) | (end[1-i]?POLLOUT:0);
        }
        if(!p[0].events&&!p[1].events) return;
        struct pollfd wait[2]={p[0],p[1]};
        for(int i=0;i<2;i++) if(!wait[i].events) wait[i].fd=-1;
        int r=poll(wait,2,900000);
        if(r<0 && errno==EINTR) continue;
        if(r<=0) return;
        for(int i=0;i<2;i++) {
            int j=1-i, ev=wait[i].revents;
            if(ev&(POLLERR|POLLNVAL)) return;
            if((ev&POLLOUT) && end[j]) {
                ssize_t n=send(p[i].fd,buf[j]+start[j],end[j]-start[j],0);
                if(n<0 && errno!=EAGAIN && errno!=EINTR) return;
                if(n>0 && (start[j]+=n)==end[j]) start[j]=end[j]=0;
            }
            if((ev&(POLLIN|POLLHUP)) && (p[i].events&POLLIN)) {
                ssize_t n=recv(p[i].fd,buf[i],sizeof buf[i],0);
                if(n<0 && errno!=EAGAIN && errno!=EINTR) return;
                if(n==0) {eof[i]=1;shutdown(p[j].fd,SHUT_WR);if(i==1)return;}
                if(n>0) end[i]=(int)n;
            } else if(ev&POLLHUP) return;
        }
    }
}

#include <launch.h>
#include <stdint.h>
int activated_fd(void);
int dial_peer(const char *host, uint16_t port);
int setup_fd(int fd);
int send_all(int fd, const void *bytes, size_t count);
void relay_pair(int a, int b, int upload);

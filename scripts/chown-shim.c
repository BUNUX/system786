/*
 * chown-shim.so - system786 build helper.
 *
 * In a single-id user namespace only gid 0 is mapped, so chown() to groups
 * like shadow(42) or mail(8) fails with EINVAL and dpkg aborts.  This shim
 * turns exactly that EINVAL into success while every other error is passed
 * through.  It is loaded via /etc/ld.so.preload only while the rootfs is
 * being built and removed afterwards.
 */
#define _GNU_SOURCE
#include <unistd.h>
#include <errno.h>
#include <sys/syscall.h>

static int ignore_einval(long r)
{
    if (r == 0)
        return 0;
    if (errno == EINVAL)
        return 0;
    return -1;
}

int chown(const char *path, uid_t owner, gid_t group)
{
    return ignore_einval(syscall(SYS_chown, path, owner, group));
}

int lchown(const char *path, uid_t owner, gid_t group)
{
    return ignore_einval(syscall(SYS_lchown, path, owner, group));
}

int fchown(int fd, uid_t owner, gid_t group)
{
    return ignore_einval(syscall(SYS_fchown, fd, owner, group));
}

int fchownat(int dirfd, const char *path, uid_t owner, gid_t group, int flags)
{
    return ignore_einval(syscall(SYS_fchownat, dirfd, path, owner, group, flags));
}

#define _GNU_SOURCE
#include <dlfcn.h>
#include <fcntl.h>
#include <poll.h>
#include <pthread.h>
#include <semaphore.h>
#include <stdarg.h>
#include <stdint.h>
#include <sys/epoll.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/select.h>
#include <sys/time.h>
#include <sys/timerfd.h>
#include <time.h>
#include <unistd.h>
#include <drm/drm.h>

#define SECOND 1000000000LL
#define NEXT(name) \
    static __typeof__(&name) next; \
    if (!next) next = (__typeof__(&name))dlsym(RTLD_NEXT, #name)

struct page {
    volatile uint32_t turn;
    volatile uint32_t slow;
    volatile int64_t from, at, wall;
};

struct view {
    int64_t slow, from, at, wall;
};

static const struct page *page;

__attribute__((constructor)) static void find_page(void) {
    int fd = open("/run/k/clock", O_RDONLY | O_CLOEXEC);
    if (fd < 0) return;
    void *got = mmap(NULL, sizeof(struct page), PROT_READ, MAP_SHARED, fd, 0);
    close(fd);
    if (got != MAP_FAILED) page = got;
}

static struct view look(void) {
    struct view v;
    uint32_t turn;
    do {
        turn = __atomic_load_n(&page->turn, __ATOMIC_ACQUIRE);
        v = (struct view){page->slow, page->from, page->at, page->wall};
        __atomic_thread_fence(__ATOMIC_ACQUIRE);
    } while ((turn & 1) || turn != page->turn);
    return v;
}

static int true_time(clockid_t clock, struct timespec *out) {
    NEXT(clock_gettime);
    return next(clock, out);
}

static int64_t flat(const struct timespec *t) { return t->tv_sec * SECOND + t->tv_nsec; }

static struct timespec split(int64_t ns) {
    if (ns < 0) ns = 0;
    return (struct timespec){ns / SECOND, ns % SECOND};
}

static int64_t true_now(void) {
    struct timespec t;
    true_time(CLOCK_MONOTONIC, &t);
    return flat(&t);
}

static int64_t shown(struct view v) { return v.at + (true_now() - v.from) / v.slow; }

static int walls(clockid_t clock) { return clock == CLOCK_REALTIME || clock == CLOCK_REALTIME_COARSE; }

static int steady(clockid_t clock) {
    return clock == CLOCK_MONOTONIC || clock == CLOCK_MONOTONIC_RAW || clock == CLOCK_MONOTONIC_COARSE || clock == CLOCK_BOOTTIME;
}

static int64_t real_moment(clockid_t clock, int64_t staged) {
    struct view v = look();
    int64_t left = staged - shown(v) - (walls(clock) ? v.wall : 0);
    struct timespec now;
    true_time(clock, &now);
    if (left > INT64_MAX / 2 / v.slow) return INT64_MAX;
    return flat(&now) + left * v.slow;
}

int clock_gettime(clockid_t clock, struct timespec *out) {
    if (!page || !(walls(clock) || steady(clock))) return true_time(clock, out);
    struct view v = look();
    *out = split(shown(v) + (walls(clock) ? v.wall : 0));
    return 0;
}

int gettimeofday(struct timeval *restrict out, void *restrict zone) {
    (void)zone;
    struct timespec t;
    clock_gettime(CLOCK_REALTIME, &t);
    *out = (struct timeval){t.tv_sec, t.tv_nsec / 1000};
    return 0;
}

time_t time(time_t *out) {
    struct timespec t;
    clock_gettime(CLOCK_REALTIME, &t);
    if (out) *out = t.tv_sec;
    return t.tv_sec;
}

int nanosleep(const struct timespec *want, struct timespec *left) {
    NEXT(nanosleep);
    if (!page) return next(want, left);
    int64_t slow = look().slow;
    struct timespec w = split(flat(want) * slow), l;
    int got = next(&w, &l);
    if (got && left) *left = split(flat(&l) / slow);
    return got;
}

int clock_nanosleep(clockid_t clock, int flags, const struct timespec *want, struct timespec *left) {
    NEXT(clock_nanosleep);
    if (!page || !(walls(clock) || steady(clock))) return next(clock, flags, want, left);
    if (flags & TIMER_ABSTIME) {
        struct timespec w = split(real_moment(clock, flat(want)));
        return next(clock, flags, &w, left);
    }
    struct timespec w = split(flat(want) * look().slow);
    return next(clock, flags, &w, left);
}

int usleep(useconds_t us) {
    struct timespec t = split(us * 1000LL);
    return nanosleep(&t, NULL);
}

unsigned sleep(unsigned s) {
    struct timespec t = {s, 0};
    return nanosleep(&t, NULL) ? s : 0;
}

static int stretch(int ms) {
    if (!page || ms <= 0) return ms;
    int64_t long_ms = ms * look().slow;
    return long_ms > INT32_MAX ? INT32_MAX : (int)long_ms;
}

int poll(struct pollfd *fds, nfds_t n, int ms) {
    NEXT(poll);
    return next(fds, n, stretch(ms));
}

int ppoll(struct pollfd *fds, nfds_t n, const struct timespec *want, const sigset_t *mask) {
    NEXT(ppoll);
    if (!page || !want) return next(fds, n, want, mask);
    struct timespec w = split(flat(want) * look().slow);
    return next(fds, n, &w, mask);
}

int epoll_wait(int fd, struct epoll_event *events, int n, int ms) {
    NEXT(epoll_wait);
    return next(fd, events, n, stretch(ms));
}

int epoll_pwait(int fd, struct epoll_event *events, int n, int ms, const sigset_t *mask) {
    NEXT(epoll_pwait);
    return next(fd, events, n, stretch(ms), mask);
}

int epoll_pwait2(int fd, struct epoll_event *events, int n, const struct timespec *want, const sigset_t *mask) {
    NEXT(epoll_pwait2);
    if (!page || !want) return next(fd, events, n, want, mask);
    struct timespec w = split(flat(want) * look().slow);
    return next(fd, events, n, &w, mask);
}

int select(int n, fd_set *restrict r, fd_set *restrict w, fd_set *restrict e, struct timeval *restrict want) {
    NEXT(select);
    if (!page || !want) return next(n, r, w, e, want);
    struct timespec t = split((want->tv_sec * SECOND + want->tv_usec * 1000) * look().slow);
    struct timeval long_want = {t.tv_sec, t.tv_nsec / 1000};
    return next(n, r, w, e, &long_want);
}

int pselect(int n, fd_set *restrict r, fd_set *restrict w, fd_set *restrict e, const struct timespec *restrict want, const sigset_t *restrict mask) {
    NEXT(pselect);
    if (!page || !want) return next(n, r, w, e, want, mask);
    struct timespec t = split(flat(want) * look().slow);
    return next(n, r, w, e, &t, mask);
}

static int fd_clock(int fd, clockid_t clock, int keep) {
    static unsigned char wall[4096];
    if (fd < 0 || fd >= 4096) return CLOCK_MONOTONIC;
    if (keep) wall[fd] = walls(clock) || clock == CLOCK_REALTIME_ALARM;
    return wall[fd] ? CLOCK_REALTIME : CLOCK_MONOTONIC;
}

int timerfd_create(clockid_t clock, int flags) {
    NEXT(timerfd_create);
    int fd = next(clock, flags);
    fd_clock(fd, clock, 1);
    return fd;
}

int timerfd_settime(int fd, int flags, const struct itimerspec *want, struct itimerspec *old) {
    NEXT(timerfd_settime);
    if (!page) return next(fd, flags, want, old);
    int64_t slow = look().slow, first = flat(&want->it_value);
    struct itimerspec w = {.it_interval = split(flat(&want->it_interval) * slow)};
    if (first) {
        int64_t when = flags & TFD_TIMER_ABSTIME ? real_moment(fd_clock(fd, 0, 0), first) : first * slow;
        w.it_value = split(when > 0 ? when : 1);
    }
    return next(fd, flags, &w, old);
}

int pthread_cond_timedwait(pthread_cond_t *restrict cond, pthread_mutex_t *restrict lock, const struct timespec *restrict want) {
    NEXT(pthread_cond_timedwait);
    if (!page) return next(cond, lock, want);
    struct timespec w = split(real_moment(want->tv_sec > SECOND ? CLOCK_REALTIME : CLOCK_MONOTONIC, flat(want)));
    return next(cond, lock, &w);
}

int pthread_cond_clockwait(pthread_cond_t *restrict cond, pthread_mutex_t *restrict lock, clockid_t clock, const struct timespec *restrict want) {
    NEXT(pthread_cond_clockwait);
    if (!page) return next(cond, lock, clock, want);
    struct timespec w = split(real_moment(clock, flat(want)));
    return next(cond, lock, clock, &w);
}

int sem_timedwait(sem_t *restrict sem, const struct timespec *restrict want) {
    NEXT(sem_timedwait);
    if (!page) return next(sem, want);
    struct timespec w = split(real_moment(CLOCK_REALTIME, flat(want)));
    return next(sem, &w);
}

int sem_clockwait(sem_t *restrict sem, clockid_t clock, const struct timespec *restrict want) {
    NEXT(sem_clockwait);
    if (!page) return next(sem, clock, want);
    struct timespec w = split(real_moment(clock, flat(want)));
    return next(sem, clock, &w);
}

int ioctl(int fd, unsigned long what, ...) {
    NEXT(ioctl);
    va_list rest;
    va_start(rest, what);
    void *arg = va_arg(rest, void *);
    va_end(rest);
    __s64 *until = !page ? NULL
                   : what == DRM_IOCTL_SYNCOBJ_WAIT ? &((struct drm_syncobj_wait *)arg)->timeout_nsec
                   : what == DRM_IOCTL_SYNCOBJ_TIMELINE_WAIT ? &((struct drm_syncobj_timeline_wait *)arg)->timeout_nsec
                   : NULL;
    if (!until || *until <= 0 || *until == INT64_MAX) return next(fd, what, arg);
    int64_t staged = *until;
    *until = real_moment(CLOCK_MONOTONIC, staged);
    int got = next(fd, what, arg);
    *until = staged;
    return got;
}

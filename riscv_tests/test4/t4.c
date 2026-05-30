// Kadane算法：寻找最大子数组和
#define MAX_SIZE 20
#include <string.h>
void *memcpy(void *dest, const void *src,unsigned int n){
    char *d = (char *)dest;
    const char *s = (char *)src;
    for (unsigned int i = 0;i < n;i++){
        d[i] = s[i];
    }
    return dest;
}
int kadane(int arr[], int n) {
    int max_so_far = arr[0];
    int curr_max = arr[0];
    int i;
    for (i = 1; i < n; i++) {
        curr_max = (arr[i] > curr_max + arr[i]) ? arr[i] : curr_max + arr[i];
        max_so_far = (max_so_far > curr_max) ? max_so_far : curr_max;
    }
    return max_so_far;
}

int main() {
    int arr[MAX_SIZE] = {-2, 1, -3, 4, -1, 2, 1, -5, 4, 3,
                         -2, 1, -3, 4, -1, 2, 1, -5, 4, 3};
    int n = MAX_SIZE;
    int result = kadane(arr, n);
    // expected: max subarray sum = 12
    return (result == 12) ? 0 : 1;
}

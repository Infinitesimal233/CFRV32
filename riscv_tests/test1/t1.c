// 二分查找：查找已排序数组中的目标值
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

int binarySearch(int arr[], int left, int right, int target) {
    while (left <= right) {
        int mid = left + (right - left) / 2;
        if (arr[mid] == target) return mid;
        if (arr[mid] < target) left = mid + 1;
        else right = mid - 1;
    }
    return -1; // 未找到
}

int main() {
    int arr[MAX_SIZE] = {11, 12, 14, 19, 22, 23, 25, 29, 33, 34,
                         41, 45, 50, 56, 64, 67, 78, 81, 87, 90};
    int n = MAX_SIZE;
    int target = 45;
    int result = binarySearch(arr, 0, n - 1, target);
    // expected: 45 at index 11
    return (result == 11) ? 0 : 1;
}

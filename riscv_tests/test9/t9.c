// 选择排序：每次选择最小元素放到数组前面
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
void selectionSort(int arr[], int n) {
    int i, j, min_idx, temp;
    for (i = 0; i < n - 1; i++) {
        min_idx = i;
        for (j = i + 1; j < n; j++) {
            if (arr[j] < arr[min_idx]) {
                min_idx = j;
            }
        }
        temp = arr[min_idx];
        arr[min_idx] = arr[i];
        arr[i] = temp;
    }
}

int main() {
    int arr[MAX_SIZE] = {64, 34, 25, 12, 22, 11, 90, 45, 78, 33,
                         19, 87, 56, 23, 41, 67, 29, 81, 14, 50};
    int n = MAX_SIZE;
    selectionSort(arr, n);
    // after sort: arr[0]=11, arr[19]=90
    return (arr[0] == 11 && arr[19] == 90) ? 0 : 1;
}

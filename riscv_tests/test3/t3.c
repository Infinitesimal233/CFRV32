// 插入排序：将元素插入到已排序的部分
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
void insertionSort(int arr[], int n) {
    int i, j, key;
    for (i = 1; i < n; i++) {
        key = arr[i];
        j = i - 1;
        while (j >= 0 && arr[j] > key) {
            arr[j + 1] = arr[j];
            j--;
        }
        arr[j + 1] = key;
    }
}

int main() {
    int arr[MAX_SIZE] = {64, 34, 25, 12, 22, 11, 90, 45, 78, 33,
                         19, 87, 56, 23, 41, 67, 29, 81, 14, 50};
    int n = MAX_SIZE;
    insertionSort(arr, n);
    // after sort: arr[0]=11, arr[19]=90
    return (arr[0] == 11 && arr[19] == 90) ? 0 : 1;
}

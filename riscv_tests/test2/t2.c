// 冒泡排序：对整数数组进行升序排序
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
void bubbleSort(int arr[], int n) {
    int i, j, temp;
    for (i = 0; i < n - 1; i++) {
        for (j = 0; j < n - i - 1; j++) {
            if (arr[j] > arr[j + 1]) {
                temp = arr[j];
                arr[j] = arr[j + 1];
                arr[j + 1] = temp;
            }
        }
    }
}

int main() {
    int arr[MAX_SIZE] = {64, 34, 25, 12, 22, 11, 90, 45, 78, 33,
                         19, 87, 56, 23, 41, 67, 29, 81, 14, 50};
    int n = MAX_SIZE;
    bubbleSort(arr, n);
    // after sort: arr[0]=11, arr[19]=90
    return (arr[0] == 11 && arr[19] == 90) ? 0 : 1;
}

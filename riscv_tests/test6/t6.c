// 归并排序：分治法合并已排序子数组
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
void merge(int arr[], int left, int mid, int right) {
    int i, j, k;
    int n1 = mid - left + 1;
    int n2 = right - mid;
    int leftArr[MAX_SIZE], rightArr[MAX_SIZE];
    for (i = 0; i < n1; i++) leftArr[i] = arr[left + i];
    for (j = 0; j < n2; j++) rightArr[j] = arr[mid + 1 + j];
    i = 0; j = 0; k = left;
    while (i < n1 && j < n2) {
        if (leftArr[i] <= rightArr[j]) arr[k++] = leftArr[i++];
        else arr[k++] = rightArr[j++];
    }
    while (i < n1) arr[k++] = leftArr[i++];
    while (j < n2) arr[k++] = rightArr[j++];
}

void mergeSort(int arr[], int left, int right) {
    if (left < right) {
        int mid = left + (right - left) / 2;
        mergeSort(arr, left, mid);
        mergeSort(arr, mid + 1, right);
        merge(arr, left, mid, right);
    }
}

int main() {
    int arr[MAX_SIZE] = {64, 34, 25, 12, 22, 11, 90, 45, 78, 33,
                         19, 87, 56, 23, 41, 67, 29, 81, 14, 50};
    int n = MAX_SIZE;
    mergeSort(arr, 0, n - 1);
    // after sort: arr[0]=11, arr[19]=90
    return (arr[0] == 11 && arr[19] == 90) ? 0 : 1;
}

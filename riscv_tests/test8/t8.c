// 数组反转：将数组元素顺序颠倒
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

void reverseArray(int arr[], int n) {
    int i, temp;
    for (i = 0; i < n / 2; i++) {
        temp = arr[i];
        arr[i] = arr[n - 1 - i];
        arr[n - 1 - i] = temp;
    }
}

int main() {
    int arr[MAX_SIZE] = {1, 2, 3, 4, 5, 6, 7, 8, 9, 10,
                         11, 12, 13, 14, 15, 16, 17, 18, 19, 20};
    int n = MAX_SIZE;
    reverseArray(arr, n);
    // after reverse: arr[0]=20, arr[19]=1
    return (arr[0] == 20 && arr[19] == 1) ? 0 : 1;
}

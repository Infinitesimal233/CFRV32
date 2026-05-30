// 矩阵转置：将矩阵行和列互换
#define N 4
#include <string.h>
void *memcpy(void *dest, const void *src,unsigned int n){
    char *d = (char *)dest;
    const char *s = (char *)src;
    for (unsigned int i = 0;i < n;i++){
        d[i] = s[i];
    }
    return dest;
}
void transpose(int matrix[N][N], int n) {
    int i, j, temp;
    for (i = 0; i < n; i++) {
        for (j = i + 1; j < n; j++) {
            temp = matrix[i][j];
            matrix[i][j] = matrix[j][i];
            matrix[j][i] = temp;
        }
    }
}

int main() {
    int matrix[N][N] = {
        {1, 2, 3, 4},
        {5, 6, 7, 8},
        {9, 10, 11, 12},
        {13, 14, 15, 16}
    };
    transpose(matrix, N);
    // after transpose: matrix[1][0]=2, matrix[0][1]=5
    return (matrix[1][0] == 2 && matrix[0][1] == 5) ? 0 : 1;
}

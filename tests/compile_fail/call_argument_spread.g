void collect(int ... values) {}

void main() {
    int[] values = [1, 2];
    collect(values...);
}

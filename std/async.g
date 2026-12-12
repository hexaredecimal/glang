struct Task<T> {}

[[prefix_operator]]
T await<T>(Task<T> task);

T block_on<T>(Task<T> task);
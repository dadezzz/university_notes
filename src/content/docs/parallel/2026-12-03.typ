#import "../_templates/starlight.typ" as starlight

#show: starlight.setup

#metadata((
  description: "Tiled GEMM kernels with OpenMP worksharing and tasks, split-k reductions, CSR-based SpMV, long-row splitting, merge-based decomposition, and reordering.",
  lang: "en",
  title: "Tiled GEMM and SpMV parallelization strategies",
))

= GEMM

The General Matrix Multiply (GEMM) operation consists of computing the following
matrix product:

$
  bold(C) = alpha bold(A) bold(B) + beta bold(C)
$

The kernels below assume $alpha = 1$ and $beta = 0$ and row-major storage for
every matrix.

== Naive kernel (i-j-k)

The most naive kernel is:

```c
for (int i = 0; i < M; i++) { // Iterate rows of A/C.
  for (int j = 0; j < N; j++) { // Iterate columns of B/C.
    double sum = 0.0;

    // Iterate elements of row i of A and column j of B.
    for (int k = 0; k < K; k++) {
      sum += A[i * K + k] * B[k * N + j];
    }

    C[i * N + j] = sum;
  }
}
```

- The row of $bold(A)$ is read consecutively.
- $bold(B)$ is read down a column, with stride $N$ in row-major storage.
- Each output has a private scalar accumulator.

== Parallel rows (i-k-j)

```c
#pragma omp parallel for schedule(static)
for (int i = 0; i < M; i++) {
  for (int j = 0; j < N; j++) {
    C[i * N + j] = 0;
  }

  for (int k = 0; k < K; k++) {
    double aik = A[i * K + k];

    for (int j = 0; j < N; j++) {
      C[i * N + j] += aik * B[k * N + j];
    }
  }
}
```

- One thread owns all updates to a row of $bold(C)$.
- The $j$ loop streams through rows of $bold(B)$ and $bold(C)$.
- Changing the loop order improves memory access locality.

Each work unit must still perform the full reduction over $k$.

== Tiling

Grouping nearby outputs into rectangular tiles of $bold(C)$ makes it possible
to:

- reuse matching blocks of $bold(A)$ and $bold(B)$ across several outputs;
- keep the working set of a tile small enough to fit in cache;
- map output tiles to threads, where each owner traverses every $k$ block;

```c
// The C tile is zeroed beforehand.

for (int kk = 0; kk < K; kk += BK) { // Iterate over k blocks.
  int ke = min(kk + BK, K);
  int ie = min(ii + BM, M);
  int je = min(jj + BN, N);

  for (int i = ii; i < ie; i++) {
    for (int k = kk; k < ke; k++) {
      double aik = A[i * K + k];

      #pragma omp simd
      for (int j = jj; j < je; j++) {
        C[i * N + j] += aik * B[k * N + j];
      }
    }
  }
}
```

The output of each tile is a distinct block of $bold(C)$, accumulated over every
$k$ block, so no reduction across tiles is needed unless the reduction itself is
split.

```c
#pragma omp parallel for collapse(2) schedule(static)
for (int ii = 0; ii < M; ii += BM) {
  for (int jj = 0; jj < N; jj += BN) {
    // `tile()` initializes its C block once, then accumulates every k block.
    tile(A, B, C, M, N, K, ii, jj, BM, BN, BK);
  }
}
```

Using `collapse(3)` over `ii`, `jj`, `kk` is unsafe because each $k$ block is
only one contribution to the tile and cannot be parallelized without
synchronization.

An alternative is to create one task per tile, but for regular GEMM static
worksharing has lower scheduling overhead.

```c
#pragma omp parallel
#pragma omp single
{
  for (int ii = 0; ii < M; ii += BM) {
    for (int jj = 0; jj < N; jj += BN) {
      #pragma omp task firstprivate(ii, jj)
      tile(A, B, C, M, N, K, ii, jj, BM, BN, BK);
    }
  }
}
```

#starlight.note(title: "Tile size", [
  With FP64 matrix values, the typical size of one block update is:

  $
    8 ("BM" "BK" + "BK" "BN" + "BM" "BN") thick upright("bytes")
  $
])

== Split-k

When $M$ and $N$ are small, the number of output tiles may be lower than the
number of threads, so some threads stay idle. Split-k increases the number of
work units by partitioning the reduction dimension $k$ as well.

Each work unit owns one $("ii", "jj", "kk")$ triple and computes the
contribution of a single $k$ block to its tile. Several work units contribute to
the same output tile, so they cannot accumulate into $bold(C)$ concurrently:
each one writes to its own partial buffer instead.

```c
// partials[kk / BK][i * N + j] holds the contribution of one k block.

#pragma omp parallel for collapse(3) schedule(static)
for (int ii = 0; ii < M; ii += BM) {
  for (int jj = 0; jj < N; jj += BN) {
    for (int kk = 0; kk < K; kk += BK) {
      partial_tile(A, B, partials, M, N, K, ii, jj, kk, BM, BN, BK);
    }
  }
}
```

Unlike the accumulation into $bold(C)$, this `collapse(3)` is safe because every
work unit writes to a distinct partial buffer.

A final reduction sums the partial buffers into $bold(C)$:

```c
#pragma omp parallel for schedule(static)
for (int i = 0; i < M; i++) {
  for (int j = 0; j < N; j++) {
    double sum = 0.0;

    for (int kk = 0; kk < K; kk += BK) {
      sum += partials[kk / BK][i * N + j];
    }

    C[i * N + j] = sum;
  }
}
```

- The extra work units improve load balance when there are few output tiles.
- The cost is $K / "BK"$ partial buffers of size $M times N$ plus a separate
  reduction pass over $bold(C)$.
- The reduction can also be folded into the kernel with atomics, at the price of
  contention on $bold(C)$.

== Final comparison

#table(
  columns: 3,
  table.header([*Choice*], [*Likely benefit*], [*Cost or constraint*]),
  [Row ownership], [Simple parallelism], [Only $M$ outer work units],
  [Output-tile ownership], [Local reuse and 2D concurrency], [Tile-size tuning],

  [Tile tasks],
  [Integration into task graphs],
  [Task creation and scheduling overhead],

  [Split-k with partial outputs],
  [Extra work units when $M$ and $N$ are small],
  [Buffers and a reduction],
)

= SpMV

SpMV involves the multiplication of a sparse matrix with a dense vector:

$
  bold(y) = bold(A) bold(x)
$

where `y[i] = sum(A[i, j] * x[j])` over entries in row $i$.

== CSR matrix storage

#starlight.img("images/csr-matrix.png", alt: "Example sparse matrix")

The CSR format is used to store the values of sparse matrices. It is composed of
three vectors:

- `row_index = [0, 2, 3, 7, 7, 10, 12]`: stores at index $n$ how many non-zero
  values are stored above the $n$-th row.
- `col_index = [0, 3, 1, 0, 2, 4, 5, 1, 3, 5, 0, 5]`: for each non-zero value it
  stores the column index where the value is found.
- `val = [10, 2, 3, 4, 5, 6, 1, 7, 8, 9, 1, 2]`: stores the value corresponding
  to the same-index entry of `col_index`.

== Serial CSR kernel

```c
for (int i = 0; i < m; i++) {
  double sum = 0.0;

  for (int k = row_index[i]; k < row_index[i + 1]; k++) {
    sum += val[k] * x[col_index[k]];
  }

  y[i] = sum;
}
```

- `val` and `col_index` are contiguous within a row.
- `x[col_index[k]]` is an indirect gather.
- An empty row skips the inner loop and stores 0.
- Total work is `O(m + nnz)`.

The outer loop can be trivially parallelized by adding
`#pragma omp parallel for schedule(static)`. However, the variable number of
non-zeros per row can result in unbalanced work.

== Split long rows

Splitting long rows requires three additional index arrays, derived from the CSR
structure above with a maximum of $q = 2$ non-zeros per segment:

- `first = [0, 1, 2, 4, 4, 6, 7]`: for each row, the index of its first segment;
  row $i$ owns the segments `first[i]` to `first[i + 1] - 1`. An empty row
  shares its index with the following row, so row 3 owns no segment.
- `begin = [0, 2, 3, 5, 7, 9, 10]`: for each segment, the index of its first
  non-zero in `val` and `col_index`.
- `end = [2, 3, 5, 7, 9, 10, 12]`: for each segment, one past the index of its
  last non-zero, so segment $s$ covers `[begin[s], end[s])`.

```c
#pragma omp parallel
{

  // Each segment writes a unique `partial[s]`.
  // Every segment contains at most `q` non-zeros.
  #pragma omp for schedule(dynamic, 1)
  for (int s = 0; s < S; s++) {
    double sum = 0.0;

    for (int k = begin[s]; k < end[s]; k++) {
      sum += val[k] * x[col_index[k]];
    }

    partial[s] = sum;
  }

  // Implicit barrier

  // One iteration gathers all partials for a row.
  // Only that iteration writes y[i].
  #pragma omp for schedule(static)
  for (int i = 0; i < m; i++) {
    double sum = 0.0;

    for (int s = first[i]; s < first[i + 1]; s++) {
      sum += partial[s];
    }

    y[i] = sum;
  }
}
```

The second loop can be avoided by updating `y[i]` atomically with
`#pragma omp atomic`, at the cost of contention when many segments belong to the
same row.

== Merge-based decomposition

Splitting long rows only balances rows longer than $q$: short rows stay whole,
so the work per segment still varies, and the number of segments $S$ depends on
the data rather than on the number of threads.

Merge-based decomposition instead partitions the non-zero stream into exactly
$T$ contiguous chunks of $ceil("nnz" / T)$ non-zeros, ignoring row boundaries. A
chunk may therefore start and end in the middle of a row, so a thread produces a
partial sum for the first and last row it touches and a complete sum for every
row entirely inside its chunk.

The chunk boundaries are merged with the row boundaries `row_index` to find, for
each thread, the row that contains its first non-zero. The merge costs
$O(T + m)$ with a linear scan, or $O(T log m)$ with one binary search per
thread.

```c
// `start[t]` is the first non-zero of thread t, with `start[T] == nnz`.
// `row_of[t]` is the row that contains `start[t]`, from the merge.
// `y` is zeroed beforehand.

#pragma omp parallel
{
  int t = omp_get_thread_num();
  int k = start[t];
  int k_end = start[t + 1];
  int i = row_of[t];

  while (k < k_end) {
    int row_end = min(k_end, row_index[i + 1]);
    double sum = 0.0;

    for (; k < row_end; k++) {
      sum += val[k] * x[col_index[k]];
    }

    // A row may be covered by several threads: accumulate atomically.
    #pragma omp atomic
    y[i] += sum;

    i++;
  }
}
```

- Every thread processes at most $ceil("nnz" / T)$ non-zeros, so the balance
  does not depend on the row length distribution.
- The number of work units equals the number of threads, so no dynamic
  scheduling is needed.
- Rows spanning several chunks are updated atomically.

== Reordering

Reordering is a preprocessing step that applies a symmetric permutation to the
matrix, $bold(A)' = P bold(A) P^T$, and the same permutation to the vectors,
$bold(x)' = P bold(x)$ and $bold(y) = P^T bold(y)'$, so the result is unchanged:
$bold(y)' = bold(A)' bold(x)'$.

The permutation is chosen to improve the memory access pattern:

- *Bandwidth reduction*: the bandwidth is the largest $|i - j|$ over all
  non-zeros $a_(i j)$. A smaller bandwidth keeps the gathered entries of
  $bold(x)$ close together, improving locality.
- *Row-length uniformity*: a permutation that mixes long and short rows makes
  the work per row more even, which helps both row ownership and merge-based
  decomposition.
- *Block structure*: a permutation that groups strongly connected rows into
  dense blocks improves reuse of $bold(x)$ within a block.

Reordering costs $O("nnz")$ to $O("nnz" log n)$ once, and the permutation must
be applied to $bold(x)$ and $bold(y)$ at every solve, which is a gather and a
scatter of $O(n)$. It pays off when the same matrix is used for many SpMVs.

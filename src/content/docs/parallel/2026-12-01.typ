#import "../_templates/starlight.typ" as starlight

#show: starlight.setup

#metadata((
  description: "Two-sided MPI messaging with blocking and nonblocking sends, deadlock avoidance with MPI_Sendrecv, barriers, communication patterns and derived datatypes.",
  lang: "en",
  title: "MPI point-to-point communication and datatypes",
))

= MPI Point-to-point communication

Inter-process communication among processes consists of synchronization and data
movement.

There are various communication modes:

- *Two-sided message passing* requires both processes to participate. The sender
  posts a send and the receiver posts a matching receive. The receiver controls
  where MPI writes the incoming data.
- *One-sided operations* support remote memory reads and writes. The origin
  initiates a transfer to a target memory window; the target exposes that window
  through MPI. MPI synchronization primitives define the order of the accesses.
- *Collective communication* involves all the processes of a communicator, for
  example in broadcast, scatter/gather or reduction operations.

Communication takes place within a communicator instance: only processes that
belong to the same communicator can exchange messages. `MPI_COMM_WORLD` is the
predefined communicator that contains every process of the job. MPI provides two
blocking primitives for message passing:

- `MPI_Send`: blocks until its send buffer can be reused;
- `MPI_Recv`: blocks until the whole message is in the receive buffer;

== Deadlocks

Blocking functions rely on the sender and the receiver cooperating: if a message
is sent but no process posts a matching receive, the sending process may stall
indefinitely.

#starlight.img(
  "images/mpi-blocking.png",
  alt: "Processes communicating synchronously",
)

Correct programs must not rely on internal message buffering.

Other sources of deadlocks are mismatches in the message envelope (source rank,
tag or communicator context) between a send and its intended receive.

`MPI_Sendrecv` posts the send and the receive together, using separate send and
receive buffers. It can be used to safely implement acknowledgements between
communicating pairs of processes.

== Nonblocking communication

Nonblocking communication lets a process initiate a send or a receive and keep
computing while the data is moved to or from a local buffer. The MPI library
handles the transfer asynchronously.

#starlight.img(
  "images/mpi-nonblocking.png",
  alt: "Processes communicating asynchronously",
)

- `MPI_Isend` and `MPI_Irecv` are the nonblocking alternatives to `MPI_Send` and
  `MPI_Recv`;
- `MPI_Wait` blocks until the send or receive associated with a request has
  completed;

= Synchronization

In the context of a communicator, `MPI_Barrier` waits until all ranks have
entered the barrier.

= Communication patterns

A communication pattern describes how processes exchange data to cooperate on a
computation.

- *Ping-pong*: two processes repeatedly exchange messages. A ping-pong benchmark
  is used to measure RTT for a fixed message size.
- *Ring*: each process sends only to the next rank and receives only from the
  previous rank. Used in token passing, reductions and pipelines.
- *Nearest-neighbor / halo exchange*: in 1D each process exchanges boundary data
  with its left/right neighbors; in 2D it exchanges with its
  north/south/east/west neighbors. Used for finite-volume and PDE solvers, heat
  equations, image convolution and Jacobi iteration.
- *Pipeline*: processes are arranged in a chain. Each process sends partial
  results to the next stage. Used in streaming, iterative refinement or
  pipelined dot products.
- *MapReduce*: map produces intermediate key-value pairs; shuffle groups the
  intermediates by key; reduce processes the values for each key. A runtime
  schedules tasks and moves the data.
- *Master-worker*: a master distributes tasks and collects results; workers
  compute tasks and return results. Useful in workloads where dynamic task
  assignment can improve load balance.

= MPI Datatypes

An MPI message buffer is described by an address, a count and a datatype. The
datatype gives the basic type and the memory layout of the data to transfer.
Derived datatypes can describe noncontiguous or mixed-type data, removing the
need for application-written packing loops.

Basic datatypes include `MPI_CHAR`, `MPI_INT`, `MPI_DOUBLE` and so on, whereas
derived datatypes are:

- `MPI_Type_vector`: equal-length blocks at a regular stride;
- `MPI_Type_create_struct`: blocks with different basic types and byte
  displacements;
- `MPI_Type_create_subarray`: an N-dimensional region within a larger dense
  array;

`MPI_Type_commit` prepares a derived datatype for communication.

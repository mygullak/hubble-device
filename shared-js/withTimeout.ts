/** An error whose message is ours, so it is safe to log as it is. */
export class ReasonError extends Error {}

export function withTimeout<T>(work: Promise<T>, timeoutMs: number, what: string): Promise<T> {
  let timer: ReturnType<typeof setTimeout>
  const timeout = new Promise<never>((_, reject) => {
    timer = setTimeout(
      () => reject(new ReasonError(`${what} took over ${timeoutMs / 1000} seconds`)),
      timeoutMs
    )
  })
  return Promise.race([work, timeout]).finally(() => clearTimeout(timer))
}

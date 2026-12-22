// Les seuls morceaux de node:test et node:assert utilisés par les tests : pas de @types/node
// (une seule dépendance de développement, esbuild).
declare module "node:test" {
  export function test(name: string, fn: () => void | Promise<void>): void;
}
declare module "node:assert/strict" {
  const assert: {
    equal(actual: unknown, expected: unknown): void;
    deepEqual(actual: unknown, expected: unknown): void;
    match(actual: string, expected: RegExp): void;
    notEqual(actual: unknown, expected: unknown): void;
  };
  export default assert;
}

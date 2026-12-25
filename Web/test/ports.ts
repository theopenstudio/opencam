// Where the end to end tests find their two servers on this computer. To run them beside another run, set
// both: TEST_PAGE_PORT for the pages, TEST_CALL_PORT for LiveKit, which also takes the next two ports
// (one for TCP, one for UDP) for the calls themselves.

function port(name: string, normal: number): number {
  const value = Number(process.env[name] || normal);
  if (!Number.isInteger(value) || value < 1024 || value > 65_533) throw new Error(`${name} is not a port: ${process.env[name]}`);
  return value;
}

export const PAGE_PORT = port('TEST_PAGE_PORT', 4173);
export const CALL_PORT = port('TEST_CALL_PORT', 7880);

import { expect } from 'chai';
import { CPABEContract } from '../contracts/cpabe-contract';
import { User } from '../models/user';
import { PublicKey } from '../models/publicKey';
import { FileMetadata } from '../models/file';
import { SystemParams } from '../models/system';

interface MockedCompositeKey {
  objectType: string;
  attributes: string[];
}

type LedgerValue = { value: Uint8Array; version: number };

type TxResult<T = unknown> = {
  result?: T;
  readSet: Map<string, number>;
  writeSet: Map<string, Uint8Array | null>;
  events: Array<{ name: string; payload: Uint8Array }>;
};

class MockLedger {
  private readonly state: Map<string, LedgerValue> = new Map();

  getState(key: string): Uint8Array {
    const entry = this.state.get(key);
    return entry ? entry.value : new Uint8Array(0);
  }

  getVersion(key: string): number {
    const entry = this.state.get(key);
    return entry ? entry.version : 0;
  }

  applyWrites(writes: Map<string, Uint8Array | null>): void {
    for (const [key, value] of writes.entries()) {
      if (value === null) {
        this.state.delete(key);
      } else {
        const nextVersion = this.getVersion(key) + 1;
        this.state.set(key, { value, version: nextVersion });
      }
    }
  }

  keys(): string[] {
    return Array.from(this.state.keys()).sort();
  }
}

class MockChaincodeStub {
  private readonly ledger: MockLedger;
  private readonly readSet: Map<string, number> = new Map();
  private readonly writeSet: Map<string, Uint8Array | null> = new Map();
  private readonly events: Array<{ name: string; payload: Uint8Array }> = [];

  constructor(ledger: MockLedger) {
    this.ledger = ledger;
  }

  async getState(key: string): Promise<Uint8Array> {
    if (this.writeSet.has(key)) {
      const value = this.writeSet.get(key);
      if (!value) {
        return new Uint8Array(0);
      }
      return value;
    }
    if (!this.readSet.has(key)) {
      this.readSet.set(key, this.ledger.getVersion(key));
    }
    return this.ledger.getState(key);
  }

  async putState(key: string, value: Uint8Array): Promise<void> {
    this.writeSet.set(key, value);
  }

  async deleteState(key: string): Promise<void> {
    this.writeSet.set(key, null);
  }

  createCompositeKey(objectType: string, attributes: string[]): string {
    return [objectType, ...attributes].join('\x00');
  }

  splitCompositeKey(compositeKey: string): MockedCompositeKey {
    const parts = compositeKey.split('\x00');
    return {
      objectType: parts[0],
      attributes: parts.slice(1),
    };
  }

  async getStateByRange(startKey: string, endKey: string): Promise<MockStateIterator> {
    const merged: Array<{ key: string; value: Uint8Array }> = [];
    const allKeys = new Set<string>([...this.ledger.keys(), ...this.writeSet.keys()]);

    const keys = Array.from(allKeys).sort();
    for (const key of keys) {
      if (key < startKey || key > endKey) {
        continue;
      }
      if (this.writeSet.has(key)) {
        const value = this.writeSet.get(key);
        if (value) {
          merged.push({ key, value });
        }
        continue;
      }
      const value = this.ledger.getState(key);
      if (value.length > 0) {
        merged.push({ key, value });
      }
    }

    return new MockStateIterator(merged);
  }

  setEvent(name: string, payload: Uint8Array): void {
    this.events.push({ name, payload });
  }

  getTxResult<T>(result?: T): TxResult<T> {
    return {
      result,
      readSet: this.readSet,
      writeSet: this.writeSet,
      events: this.events,
    };
  }
}

class MockStateIterator {
  private index = 0;
  private readonly results: Array<{ key: string; value: Uint8Array }>;

  constructor(results: Array<{ key: string; value: Uint8Array }>) {
    this.results = results;
  }

  async next() {
    if (this.index >= this.results.length) {
      return { done: true, value: undefined };
    }

    const result = this.results[this.index++];
    return {
      done: false,
      value: {
        key: result.key,
        value: result.value,
      },
    };
  }

  async close(): Promise<void> {
    // No-op for mock
  }
}

class MockClientIdentity {
  private readonly mspId?: string;
  private readonly id: string;
  private readonly cert?: string;
  private readonly role?: string;

  constructor(mspId: string | undefined, id: string, cert?: string, role?: string) {
    this.mspId = mspId;
    this.id = id;
    this.cert = cert;
    this.role = role;
  }

  getMSPID(): string | undefined {
    return this.mspId;
  }

  getID(): string {
    return this.id;
  }

  getX509Certificate(): string | undefined {
    return this.cert;
  }

  getAttributeValue(name: string): string | null {
    if (name === 'role') {
      return this.role ?? null;
    }
    return null;
  }
}

class MockContext {
  stub: MockChaincodeStub;
  clientIdentity: MockClientIdentity;

  constructor(stub: MockChaincodeStub, clientIdentity: MockClientIdentity) {
    this.stub = stub;
    this.clientIdentity = clientIdentity;
  }
}

class TransactionSimulator {
  private readonly peers: MockLedger[];

  constructor(peerCount: number) {
    this.peers = Array.from({ length: peerCount }, () => new MockLedger());
  }

  getLedger(peerIndex = 0): MockLedger {
    return this.peers[peerIndex];
  }

  async endorseAndCommit<T>(
    invoke: (ctx: MockContext) => Promise<T>,
    identity: MockClientIdentity
  ): Promise<{ result?: T; events: Array<{ name: string; payload: Uint8Array }> }> {
    const peerResults: TxResult<T>[] = [];

    for (const peer of this.peers) {
      const stub = new MockChaincodeStub(peer);
      const ctx = new MockContext(stub, identity);
      const result = await invoke(ctx);
      peerResults.push(stub.getTxResult(result));
    }

    const canonical = JSON.stringify(
      Array.from(peerResults[0].writeSet.entries()).map(([k, v]) => [k, v ? Buffer.from(v).toString('base64') : null])
    );
    for (const result of peerResults) {
      const serialized = JSON.stringify(
        Array.from(result.writeSet.entries()).map(([k, v]) => [k, v ? Buffer.from(v).toString('base64') : null])
      );
      expect(serialized).to.equal(canonical);
    }

    for (const peer of this.peers) {
      const peerResult = peerResults[0];
      for (const [key, version] of peerResult.readSet.entries()) {
        const currentVersion = peer.getVersion(key);
        if (currentVersion !== version) {
          throw new Error(`MVCC_READ_CONFLICT on ${key}`);
        }
      }
      peer.applyWrites(peerResult.writeSet);
    }

    return { result: peerResults[0].result, events: peerResults[0].events };
  }
}

function createMockUser(userId = 'user1', attributes: string[] = ['attr1', 'attr2']): User {
  return {
    userId,
    attributes,
    certificate: `-----BEGIN CERTIFICATE-----\nMIIC${userId}-----END CERTIFICATE-----`,
    isRevoked: false,
    createdAt: '2026-03-28T00:00:00.000Z',
  };
}

function createMockPublicKey(userId = 'user1', AK = 'AK1234'): PublicKey {
  return {
    userId,
    AK,
    K: `K_${userId}`,
    L: `L_${userId}`,
    attributes: {
      attr1: `key_attr1_${userId}`,
      attr2: `key_attr2_${userId}`,
    },
    status: 'ACTIVE',
    createdAt: '2026-03-28T00:00:00.000Z',
  };
}

function createMockFileMetadata(
  fileId = 'file1',
  ownerId = 'user1',
  policy = '(attr1 AND attr2) OR attr3'
): FileMetadata {
  return {
    fileId,
    ownerId,
    policy,
    fileHash: `hash_${fileId}`,
    storagePath: `/storage/${fileId}`,
    createdAt: new Date().toISOString(),
  };
}

function createMockSystemParams(): SystemParams {
  return {
    g: 'generator_point_g',
    e_gg_alpha: 'pairing_e_gg_alpha_value',
    hashFunctions: ['SHA256', 'SHA512'],
    createdAt: '2026-03-28T00:00:00.000Z',
  };
}

describe('Fabric Realism', () => {
  it('should endorse, commit, and query consistently across peers', async () => {
    const simulator = new TransactionSimulator(3);
    const contract = new CPABEContract();
    const identity = new MockClientIdentity('Org1MSP', 'x509::/CN=admin', undefined, 'admin');

    await simulator.endorseAndCommit(
      async (ctx) => contract.initSystem(ctx as any, JSON.stringify(createMockSystemParams())),
      identity
    );

    await simulator.endorseAndCommit(
      async (ctx) => contract.registerUser(ctx as any, JSON.stringify(createMockUser('user1'))),
      identity
    );

    await simulator.endorseAndCommit(
      async (ctx) => contract.storePublicKey(ctx as any, JSON.stringify(createMockPublicKey('user1', 'AK1'))),
      identity
    );

    const ctx = new MockContext(new MockChaincodeStub(simulator.getLedger(0)), identity);
    const user = await contract.getUser(ctx as any, 'user1');
    const key = await contract.getPublicKey(ctx as any, 'user1');

    expect(user.userId).to.equal('user1');
    expect(key.AK).to.equal('AK1');
  });

  it('should persist state across transactions', async () => {
    const simulator = new TransactionSimulator(2);
    const contract = new CPABEContract();
    const identity = new MockClientIdentity('Org1MSP', 'x509::/CN=admin', undefined, 'admin');

    await simulator.endorseAndCommit(
      async (ctx) => contract.initSystem(ctx as any, JSON.stringify(createMockSystemParams())),
      identity
    );

    await simulator.endorseAndCommit(
      async (ctx) => contract.registerUser(ctx as any, JSON.stringify(createMockUser('userX'))),
      identity
    );

    const ctx = new MockContext(new MockChaincodeStub(simulator.getLedger(1)), identity);
    const user = await contract.getUser(ctx as any, 'userX');
    expect(user.userId).to.equal('userX');
  });
});

describe('Identity & MSP', () => {
  it('should allow Org1MSP admin to create user', async () => {
    const simulator = new TransactionSimulator(1);
    const contract = new CPABEContract();
    const org1 = new MockClientIdentity('Org1MSP', 'x509::/CN=org1-admin', undefined, 'admin');

    await simulator.endorseAndCommit(
      async (ctx) => contract.initSystem(ctx as any, JSON.stringify(createMockSystemParams())),
      org1
    );

    await simulator.endorseAndCommit(
      async (ctx) => contract.registerUser(ctx as any, JSON.stringify(createMockUser('org1-user'))),
      org1
    );

    const ctx = new MockContext(new MockChaincodeStub(simulator.getLedger()), org1);
    const user = await contract.getUser(ctx as any, 'org1-user');
    expect(user.userId).to.equal('org1-user');
  });

  it('should reject Org2MSP for admin functions', async () => {
    const simulator = new TransactionSimulator(1);
    const contract = new CPABEContract();
    const org2 = new MockClientIdentity('Org2MSP', 'x509::/CN=org2-user', undefined, 'user');

    await simulator.endorseAndCommit(
      async (ctx) => contract.initSystem(ctx as any, JSON.stringify(createMockSystemParams())),
      org2
    );

    let error: Error | null = null;
    try {
      await simulator.endorseAndCommit(
        async (ctx) => contract.registerUser(ctx as any, JSON.stringify(createMockUser('org2-user'))),
        org2
      );
    } catch (e) {
      error = e as Error;
    }

    expect(error).to.exist;
    expect(error!.message).to.include('Unauthorized MSP');
    expect(error!.message).to.include('Org2MSP');
  });

  it('should reject missing MSP', async () => {
    const simulator = new TransactionSimulator(1);
    const contract = new CPABEContract();
    const org1 = new MockClientIdentity('Org1MSP', 'x509::/CN=org1-admin', undefined, 'admin');

    await simulator.endorseAndCommit(
      async (ctx) => contract.initSystem(ctx as any, JSON.stringify(createMockSystemParams())),
      org1
    );

    const missing = new MockClientIdentity(undefined, 'x509::/CN=unknown', undefined, 'admin');
    let error: Error | null = null;
    try {
      await simulator.endorseAndCommit(
        async (ctx) => contract.registerUser(ctx as any, JSON.stringify(createMockUser('nocert-user'))),
        missing
      );
    } catch (e) {
      error = e as Error;
    }

    expect(error).to.exist;
    expect(error!.message).to.include('Unauthorized MSP: unknown');
  });

  it('should reject invalid MSP ID', async () => {
    const simulator = new TransactionSimulator(1);
    const contract = new CPABEContract();
    const badOrg = new MockClientIdentity('BadMSP', 'x509::/CN=bad-org', undefined, 'user');

    let error: Error | null = null;
    try {
      await simulator.endorseAndCommit(
        async (ctx) => contract.registerUser(ctx as any, JSON.stringify(createMockUser('badmsp-user'))),
        badOrg
      );
    } catch (e) {
      error = e as Error;
    }

    expect(error).to.exist;
    expect(error!.message).to.include('Unauthorized MSP: BadMSP');
  });

  it('should reject tampered role for admin functions', async () => {
    const simulator = new TransactionSimulator(1);
    const contract = new CPABEContract();
    const tampered = new MockClientIdentity('Org1MSP', 'x509::/CN=tampered', undefined, 'user');

    let error: Error | null = null;
    try {
      await simulator.endorseAndCommit(
        async (ctx) => contract.registerUser(ctx as any, JSON.stringify(createMockUser('tampered-user'))),
        tampered
      );
    } catch (e) {
      error = e as Error;
    }

    expect(error).to.exist;
    expect(error!.message).to.include('Unauthorized role');
  });

  it('should reject MSP spoofing attempt', async () => {
    const simulator = new TransactionSimulator(1);
    const contract = new CPABEContract();
    const spoofed = new MockClientIdentity('Org2MSP', 'x509::/CN=spoofed', undefined, 'admin');

    let error: Error | null = null;
    try {
      await simulator.endorseAndCommit(
        async (ctx) => contract.registerUser(ctx as any, JSON.stringify(createMockUser('spoofed-user'))),
        spoofed
      );
    } catch (e) {
      error = e as Error;
    }

    expect(error).to.exist;
    expect(error!.message).to.include('Unauthorized MSP: Org2MSP');
  });
});

describe('File Access Control (MSP)', () => {
  it('should allow owner MSP and admin to read file metadata', async () => {
    const simulator = new TransactionSimulator(1);
    const contract = new CPABEContract();
    const admin = new MockClientIdentity('Org1MSP', 'x509::/CN=org1-admin', undefined, 'admin');
    const org2 = new MockClientIdentity('Org2MSP', 'x509::/CN=org2-user', undefined, 'user');
    const org3 = new MockClientIdentity('Org3MSP', 'x509::/CN=org3-user', undefined, 'user');

    await simulator.endorseAndCommit(
      async (ctx) => contract.initSystem(ctx as any, JSON.stringify(createMockSystemParams())),
      admin
    );

    await simulator.endorseAndCommit(
      async (ctx) => contract.registerUser(ctx as any, JSON.stringify(createMockUser('file-owner'))),
      admin
    );

    await simulator.endorseAndCommit(
      async (ctx) =>
        contract.storeFileMetadata(ctx as any, JSON.stringify(createMockFileMetadata('file-1', 'file-owner'))),
      org2
    );

    const ownerCtx = new MockContext(new MockChaincodeStub(simulator.getLedger()), org2);
    const ownerFile = await contract.getFile(ownerCtx as any, 'file-1');
    expect(ownerFile.fileId).to.equal('file-1');
    expect(ownerFile.ownerMSP).to.equal('Org2MSP');

    const adminCtx = new MockContext(new MockChaincodeStub(simulator.getLedger()), admin);
    const adminFile = await contract.getFile(adminCtx as any, 'file-1');
    expect(adminFile.fileId).to.equal('file-1');

    const org3Ctx = new MockContext(new MockChaincodeStub(simulator.getLedger()), org3);
    let error: Error | null = null;
    try {
      await contract.getFile(org3Ctx as any, 'file-1');
    } catch (e) {
      error = e as Error;
    }

    expect(error).to.exist;
    expect(error!.message).to.include('Unauthorized MSP');
  });

  it('should restrict getFilesByOwner to owner MSP or admin', async () => {
    const simulator = new TransactionSimulator(1);
    const contract = new CPABEContract();
    const admin = new MockClientIdentity('Org1MSP', 'x509::/CN=org1-admin', undefined, 'admin');
    const org2 = new MockClientIdentity('Org2MSP', 'x509::/CN=org2-user', undefined, 'user');
    const org3 = new MockClientIdentity('Org3MSP', 'x509::/CN=org3-user', undefined, 'user');

    await simulator.endorseAndCommit(
      async (ctx) => contract.initSystem(ctx as any, JSON.stringify(createMockSystemParams())),
      admin
    );

    await simulator.endorseAndCommit(
      async (ctx) => contract.registerUser(ctx as any, JSON.stringify(createMockUser('owner-a'))),
      admin
    );

    await simulator.endorseAndCommit(
      async (ctx) =>
        contract.storeFileMetadata(ctx as any, JSON.stringify(createMockFileMetadata('file-a1', 'owner-a'))),
      org2
    );

    await simulator.endorseAndCommit(
      async (ctx) =>
        contract.storeFileMetadata(ctx as any, JSON.stringify(createMockFileMetadata('file-a2', 'owner-a'))),
      org2
    );

    const ownerCtx = new MockContext(new MockChaincodeStub(simulator.getLedger()), org2);
    const ownerFiles = await contract.getFilesByOwner(ownerCtx as any, 'owner-a');
    expect(ownerFiles).to.have.lengthOf(2);

    const adminCtx = new MockContext(new MockChaincodeStub(simulator.getLedger()), admin);
    const adminFiles = await contract.getFilesByOwner(adminCtx as any, 'owner-a');
    expect(adminFiles).to.have.lengthOf(2);

    const org3Ctx = new MockContext(new MockChaincodeStub(simulator.getLedger()), org3);
    let error: Error | null = null;
    try {
      await contract.getFilesByOwner(org3Ctx as any, 'owner-a');
    } catch (e) {
      error = e as Error;
    }

    expect(error).to.exist;
    expect(error!.message).to.include('Unauthorized MSP');
  });
});

describe('Concurrency', () => {
  it('should detect MVCC conflict on concurrent writes', async () => {
    const ledger = new MockLedger();
    const contract = new CPABEContract();
    const identity = new MockClientIdentity('Org1MSP', 'x509::/CN=admin', undefined, 'admin');

    const tx1Stub = new MockChaincodeStub(ledger);
    const tx2Stub = new MockChaincodeStub(ledger);

    const ctx1 = new MockContext(tx1Stub, identity);
    const ctx2 = new MockContext(tx2Stub, identity);

    await contract.initSystem(ctx1 as any, JSON.stringify(createMockSystemParams()));
    ledger.applyWrites(tx1Stub.getTxResult().writeSet);

    await contract.registerUser(ctx1 as any, JSON.stringify(createMockUser('conflict-user')));
    await contract.registerUser(ctx2 as any, JSON.stringify(createMockUser('conflict-user')));

    ledger.applyWrites(tx1Stub.getTxResult().writeSet);

    let error: Error | null = null;
    try {
      for (const [key, version] of tx2Stub.getTxResult().readSet.entries()) {
        const currentVersion = ledger.getVersion(key);
        if (currentVersion !== version) {
          throw new Error(`MVCC_READ_CONFLICT on ${key}`);
        }
      }
      ledger.applyWrites(tx2Stub.getTxResult().writeSet);
    } catch (e) {
      error = e as Error;
    }

    expect(error).to.exist;
    expect(error!.message).to.include('MVCC_READ_CONFLICT');
  });

  it('should support rapid repeated transactions without state loss', async () => {
    const simulator = new TransactionSimulator(1);
    const contract = new CPABEContract();
    const identity = new MockClientIdentity('Org1MSP', 'x509::/CN=admin', undefined, 'admin');

    await simulator.endorseAndCommit(
      async (ctx) => contract.initSystem(ctx as any, JSON.stringify(createMockSystemParams())),
      identity
    );

    for (let i = 0; i < 20; i++) {
      await simulator.endorseAndCommit(
        async (ctx) => contract.registerUser(ctx as any, JSON.stringify(createMockUser(`rapid-${i}`))),
        identity
      );
    }

    const ctx = new MockContext(new MockChaincodeStub(simulator.getLedger()), identity);
    const user = await contract.getUser(ctx as any, 'rapid-19');
    expect(user.userId).to.equal('rapid-19');
  });
});

describe('Event Emission', () => {
  it('should emit events for system init, user registration, and key storage', async () => {
    const simulator = new TransactionSimulator(1);
    const contract = new CPABEContract();
    const identity = new MockClientIdentity('Org1MSP', 'x509::/CN=admin', undefined, 'admin');

    const initResult = await simulator.endorseAndCommit(
      async (ctx) => contract.initSystem(ctx as any, JSON.stringify(createMockSystemParams())),
      identity
    );
    expect(initResult.events[0].name).to.equal('SystemInitialized');

    const registerResult = await simulator.endorseAndCommit(
      async (ctx) => contract.registerUser(ctx as any, JSON.stringify(createMockUser('event-user'))),
      identity
    );
    expect(registerResult.events[0].name).to.equal('UserRegistered');

    const keyResult = await simulator.endorseAndCommit(
      async (ctx) => contract.storePublicKey(ctx as any, JSON.stringify(createMockPublicKey('event-user', 'AK-EVT'))),
      identity
    );
    expect(keyResult.events[0].name).to.equal('PublicKeyStored');
  });

  it('should emit UserRevoked event on revokeUser', async () => {
    const simulator = new TransactionSimulator(1);
    const contract = new CPABEContract();
    const identity = new MockClientIdentity('Org1MSP', 'x509::/CN=admin', undefined, 'admin');

    await simulator.endorseAndCommit(
      async (ctx) => contract.initSystem(ctx as any, JSON.stringify(createMockSystemParams())),
      identity
    );
    await simulator.endorseAndCommit(
      async (ctx) => contract.registerUser(ctx as any, JSON.stringify(createMockUser('rev-user'))),
      identity
    );

    const revokeResult = await simulator.endorseAndCommit(
      async (ctx) => contract.revokeUser(ctx as any, 'rev-user'),
      identity
    );

    expect(revokeResult.events[0].name).to.equal('UserRevoked');
  });
});

describe('Edge Cases', () => {
  it('should handle very large attribute list', async () => {
    const simulator = new TransactionSimulator(1);
    const contract = new CPABEContract();
    const identity = new MockClientIdentity('Org1MSP', 'x509::/CN=admin', undefined, 'admin');

    await simulator.endorseAndCommit(
      async (ctx) => contract.initSystem(ctx as any, JSON.stringify(createMockSystemParams())),
      identity
    );

    const attrs = Array.from({ length: 200 }, (_, i) => `attr_${i}`);
    await simulator.endorseAndCommit(
      async (ctx) => contract.registerUser(ctx as any, JSON.stringify(createMockUser('big-user', attrs))),
      identity
    );

    const ctx = new MockContext(new MockChaincodeStub(simulator.getLedger()), identity);
    const user = await contract.getUser(ctx as any, 'big-user');
    expect(user.attributes).to.have.lengthOf(200);
  });

  it('should reject empty userId input', async () => {
    const simulator = new TransactionSimulator(1);
    const contract = new CPABEContract();
    const identity = new MockClientIdentity('Org1MSP', 'x509::/CN=admin', undefined, 'admin');

    await simulator.endorseAndCommit(
      async (ctx) => contract.initSystem(ctx as any, JSON.stringify(createMockSystemParams())),
      identity
    );

    let error: Error | null = null;
    try {
      await simulator.endorseAndCommit(
        async (ctx) => contract.registerUser(ctx as any, JSON.stringify(createMockUser(''))),
        identity
      );
    } catch (e) {
      error = e as Error;
    }

    expect(error).to.exist;
  });

  it('should allow special characters in userId but keep composite keys stable', async () => {
    const simulator = new TransactionSimulator(1);
    const contract = new CPABEContract();
    const identity = new MockClientIdentity('Org1MSP', 'x509::/CN=admin', undefined, 'admin');

    await simulator.endorseAndCommit(
      async (ctx) => contract.initSystem(ctx as any, JSON.stringify(createMockSystemParams())),
      identity
    );

    const userId = 'user:with:special|chars';
    await simulator.endorseAndCommit(
      async (ctx) => contract.registerUser(ctx as any, JSON.stringify(createMockUser(userId))),
      identity
    );

    const ctx = new MockContext(new MockChaincodeStub(simulator.getLedger()), identity);
    const user = await contract.getUser(ctx as any, userId);
    expect(user.userId).to.equal(userId);
  });

  it('should detect AK collisions at scale', async () => {
    const simulator = new TransactionSimulator(1);
    const contract = new CPABEContract();
    const identity = new MockClientIdentity('Org1MSP', 'x509::/CN=admin', undefined, 'admin');

    await simulator.endorseAndCommit(
      async (ctx) => contract.initSystem(ctx as any, JSON.stringify(createMockSystemParams())),
      identity
    );

    await simulator.endorseAndCommit(
      async (ctx) => contract.registerUser(ctx as any, JSON.stringify(createMockUser('u1'))),
      identity
    );
    await simulator.endorseAndCommit(
      async (ctx) => contract.registerUser(ctx as any, JSON.stringify(createMockUser('u2'))),
      identity
    );

    await simulator.endorseAndCommit(
      async (ctx) => contract.storePublicKey(ctx as any, JSON.stringify(createMockPublicKey('u1', 'AK_COLLIDE'))),
      identity
    );

    let error: Error | null = null;
    try {
      await simulator.endorseAndCommit(
        async (ctx) => contract.storePublicKey(ctx as any, JSON.stringify(createMockPublicKey('u2', 'AK_COLLIDE'))),
        identity
      );
    } catch (e) {
      error = e as Error;
    }

    expect(error).to.exist;
    expect(error!.message).to.include('already exists');
  });

  it('should surface ledger corruption when invalid JSON is stored', async () => {
    const ledger = new MockLedger();
    const contract = new CPABEContract();
    const identity = new MockClientIdentity('Org1MSP', 'x509::/CN=admin', undefined, 'admin');

    const stub = new MockChaincodeStub(ledger);
    const ctx = new MockContext(stub, identity);
    await contract.initSystem(ctx as any, JSON.stringify(createMockSystemParams()));
    ledger.applyWrites(stub.getTxResult().writeSet);

    const userKey = stub.createCompositeKey('USER', ['corrupt-user']);
    await stub.putState(userKey, Buffer.from('{notJson'));
    ledger.applyWrites(stub.getTxResult().writeSet);

    let error: Error | null = null;
    try {
      await contract.getUser(ctx as any, 'corrupt-user');
    } catch (e) {
      error = e as Error;
    }

    expect(error).to.exist;
  });
});

describe('Fabric SDK Example (optional)', () => {
  it('should show a gateway flow (pending)', function () {
    const gatewayConfig = {
      channelName: 'cpabechannel',
      chaincodeName: 'cpabe-chaincode',
      mspId: 'Org1MSP',
      peerEndpoint: 'localhost:7051',
    };

    expect(gatewayConfig.channelName).to.equal('cpabechannel');
    expect(gatewayConfig.chaincodeName).to.equal('cpabe-chaincode');
    expect(gatewayConfig.mspId).to.equal('Org1MSP');
  });
});

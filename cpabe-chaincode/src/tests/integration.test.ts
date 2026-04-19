import { expect } from 'chai';
import { CPABEContract } from '../contracts/cpabe-contract';
import { User } from '../models/user';
import { PublicKey } from '../models/publicKey';
import { SystemParams } from '../models/system';

interface MockedCompositeKey {
  objectType: string;
  attributes: string[];
}

class MockChaincodeStub {
  private state: Map<string, Uint8Array> = new Map();
  private events: Array<{ name: string; payload: Uint8Array }> = [];

  async getState(key: string): Promise<Uint8Array> {
    const value = this.state.get(key);
    return value || new Uint8Array(0);
  }

  async putState(key: string, value: Uint8Array): Promise<void> {
    this.state.set(key, value);
  }

  async deleteState(key: string): Promise<void> {
    this.state.delete(key);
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
    const keysInRange: Array<{ key: string; value: Uint8Array }> = [];

    for (const [key, value] of this.state.entries()) {
      if (key >= startKey && key <= endKey) {
        keysInRange.push({ key, value });
      }
    }

    return new MockStateIterator(keysInRange);
  }

  setEvent(name: string, payload: Uint8Array): void {
    this.events.push({ name, payload });
  }

  getEvents() {
    return this.events;
  }

  clearState(): void {
    this.state.clear();
    this.events = [];
  }
}

class MockStateIterator {
  private index = 0;
  private results: Array<{ key: string; value: Uint8Array }>;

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
  private readonly role?: string;

  constructor(mspId: string | undefined, id: string, role?: string) {
    this.mspId = mspId;
    this.id = id;
    this.role = role;
  }

  getMSPID(): string | undefined {
    return this.mspId;
  }

  getID(): string {
    return this.id;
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

  constructor() {
    this.stub = new MockChaincodeStub();
    this.clientIdentity = new MockClientIdentity('Org1MSP', 'x509::/CN=integration', 'admin');
  }
}

function createMockUser(userId = 'user1', attributes: string[] = ['Doctor', 'HospitalA']): User {
  return {
    userId,
    attributes,
    certificate: `-----BEGIN CERTIFICATE-----\nMIIC${userId}-----END CERTIFICATE-----`,
    isRevoked: false,
    createdAt: new Date().toISOString(),
  };
}

function createMockPublicKey(userId = 'user1', AK = 'AK1234'): PublicKey {
  return {
    userId,
    AK,
    K: `K_${userId}`,
    L: `L_${userId}`,
    attributes: {
      Doctor: `key_Doctor_${userId}`,
      HospitalA: `key_HospitalA_${userId}`,
    },
    status: 'ACTIVE',
    createdAt: new Date().toISOString(),
  };
}

function createMockSystemParams(): SystemParams {
  return {
    g: 'generator_point_g',
    e_gg_alpha: 'pairing_e_gg_alpha_value',
    hashFunctions: ['SHA256', 'SHA512'],
    createdAt: new Date().toISOString(),
  };
}

const mockCPABE = {
  encrypt: (data: string, policy: string) => {
    return {
      ciphertext: `enc(${data})`,
      policy,
      ctp: `ctp(${policy})`,
    };
  },
  partialDecrypt: (cipher: { policy: string }, userAttrs: string[], isRevoked: boolean) => {
    if (isRevoked) {
      return { accessGranted: false, reason: 'revoked' };
    }
    const policyAttrs = cipher.policy.replace(/[()]/g, '').split(/\s+AND\s+|\s+OR\s+/);
    const allowed = policyAttrs.every((attr) => userAttrs.includes(attr));
    return {
      accessGranted: allowed,
      partial: allowed ? `partial(${cipher.policy})` : undefined,
    };
  },
  finalDecrypt: (ciphertext: string, partial: string | undefined) => {
    if (!partial) {
      throw new Error('missing partial result');
    }
    return ciphertext.replace(/^enc\(/, '').replace(/\)$/, '');
  },
};

describe('Integration', () => {
  it('should complete full CP-ABE lifecycle and enforce revocation', async () => {
    const contract = new CPABEContract();
    const ctx = new MockContext();

    await contract.initSystem(ctx as any, JSON.stringify(createMockSystemParams()));

    const user = createMockUser('alice', ['Doctor', 'HospitalA']);
    await contract.registerUser(ctx as any, JSON.stringify(user));

    const dkp = createMockPublicKey('alice', 'AK-alice');
    await contract.storePublicKey(ctx as any, JSON.stringify(dkp));

    const encrypted = mockCPABE.encrypt('patient-data', '(Doctor AND HospitalA)');

    const partial = mockCPABE.partialDecrypt(encrypted, user.attributes, false);
    expect(partial.accessGranted).to.equal(true);

    const plaintext = mockCPABE.finalDecrypt(encrypted.ciphertext, partial.partial);
    expect(plaintext).to.equal('patient-data');

    await contract.revokeUser(ctx as any, 'alice');

    const revokedUser = await contract.getUser(ctx as any, 'alice');
    expect(revokedUser.isRevoked).to.equal(true);
    const dkpKey = ctx.stub.createCompositeKey('DKP', ['alice']);
    const revokedKeyRaw = await ctx.stub.getState(dkpKey);
    const revokedKey = JSON.parse(Buffer.from(revokedKeyRaw).toString()) as PublicKey;
    expect(revokedKey.status).to.equal('REVOKED');

    const blocked = mockCPABE.partialDecrypt(encrypted, user.attributes, revokedUser.isRevoked);
    expect(blocked.accessGranted).to.equal(false);
    expect(blocked.reason).to.equal('revoked');
  });

  it('should fail decryption if attributes do not satisfy policy', async () => {
    const contract = new CPABEContract();
    const ctx = new MockContext();

    await contract.initSystem(ctx as any, JSON.stringify(createMockSystemParams()));

    const user = createMockUser('bob', ['Doctor']);
    await contract.registerUser(ctx as any, JSON.stringify(user));

    const dkp = createMockPublicKey('bob', 'AK-bob');
    await contract.storePublicKey(ctx as any, JSON.stringify(dkp));

    const encrypted = mockCPABE.encrypt('policy-data', '(Doctor AND HospitalA)');

    const partial = mockCPABE.partialDecrypt(encrypted, user.attributes, false);
    expect(partial.accessGranted).to.equal(false);
  });

  it('should fail final decrypt if partial result is missing', async () => {
    const encrypted = mockCPABE.encrypt('x', '(Doctor)');

    let error: Error | null = null;
    try {
      mockCPABE.finalDecrypt(encrypted.ciphertext, undefined);
    } catch (e) {
      error = e as Error;
    }

    expect(error).to.exist;
    expect(error!.message).to.include('missing partial');
  });
});

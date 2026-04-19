import { expect } from 'chai';
import * as sinon from 'sinon';
import { CPABEContract } from '../contracts/cpabe-contract';
import { User } from '../models/user';
import { PublicKey } from '../models/publicKey';
import { FileMetadata } from '../models/file';
import { SystemParams } from '../models/system';

/**
 * Mock Context and Stub for testing
 * Implements the fabric-contract-api interfaces
 */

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
    // Fabric composite key format: objectType + '\x00' + attribute1 + '\x00' + attribute2 + ...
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

  getStateValue(key: string): string | undefined {
    const value = this.state.get(key);
    return value ? Buffer.from(value).toString() : undefined;
  }

  getStateKeys(): string[] {
    return Array.from(this.state.keys());
  }

  clearState(): void {
    this.state.clear();
    this.events = [];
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

class MockContext {
  stub: MockChaincodeStub;
  clientIdentity: MockClientIdentity;

  constructor() {
    this.stub = new MockChaincodeStub();
    this.clientIdentity = new MockClientIdentity(
      'Org1MSP',
      'x509::/CN=test-user::/C=US/ST=CA/O=Org1',
      'admin'
    );
  }
}

/**
 * Test Suite for CP-ABE Chaincode
 * Tests all critical functionalities including:
 * - User management
 * - Public key storage and overwrite protection
 * - AK collision detection
 * - File metadata management
 * - Access validation
 * - User revocation
 * - AK-based traceability
 * - Iterator safety
 */

describe('CPABE Chaincode Test Suite', () => {
  let contract: CPABEContract;
  let mockContext: MockContext;

  /**
   * Helper: Create mock user for testing
   */
  function createMockUser(userId: string = 'user1', attributes: string[] = ['attr1', 'attr2']): User {
    return {
      userId,
      attributes,
      certificate: `-----BEGIN CERTIFICATE-----\nMIIC${userId}-----END CERTIFICATE-----`,
      isRevoked: false,
      createdAt: new Date().toISOString(),
    };
  }

  /**
   * Helper: Create mock public key for testing
   */
  function createMockPublicKey(userId: string = 'user1', AK: string = 'AK1234'): PublicKey {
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
      createdAt: new Date().toISOString(),
    };
  }

  /**
   * Helper: Create mock file metadata for testing
   */
  function createMockFileMetadata(
    fileId: string = 'file1',
    ownerId: string = 'user1',
    policy: string = '(attr1 AND attr2) OR attr3'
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

  /**
   * Helper: Create mock system params
   */
  function createMockSystemParams(): SystemParams {
    return {
      g: 'generator_point_g',
      e_gg_alpha: 'pairing_e_gg_alpha_value',
      hashFunctions: ['SHA256', 'SHA512'],
      createdAt: new Date().toISOString(),
    };
  }

  /**
   * Setup and teardown
   */
  beforeEach(() => {
    contract = new CPABEContract();
    mockContext = new MockContext();
  });

  afterEach(() => {
    // Clear mock state
    mockContext.stub.clearState();
  });

  // ============================================================
  // TEST 0: System Initialization
  // ============================================================

  describe('System Initialization', () => {
    it('should initialize system parameters successfully', async () => {
      // Arrange
      const systemParams = createMockSystemParams();
      const paramsJson = JSON.stringify(systemParams);

      // Act
      await contract.initSystem(mockContext as any, paramsJson);

      // Assert
      const storedParams = await contract.getSystemParams(mockContext as any);
      expect(storedParams.g).to.equal(systemParams.g);
      expect(storedParams.e_gg_alpha).to.equal(systemParams.e_gg_alpha);
      expect(storedParams.hashFunctions).to.deep.equal(systemParams.hashFunctions);
    });

    it('should reject system re-initialization', async () => {
      // Arrange
      const systemParams = createMockSystemParams();
      const paramsJson = JSON.stringify(systemParams);

      // Act & Assert
      await contract.initSystem(mockContext as any, paramsJson);

      // Try to initialize again - should fail
      let error: Error | null = null;
      try {
        await contract.initSystem(mockContext as any, paramsJson);
      } catch (e) {
        error = e as Error;
      }

      expect(error).to.exist;
      expect(error!.message).to.include('System already initialized');
    });

    it('should reject invalid system parameters', async () => {
      // Arrange
      const invalidParams = { g: '', e_gg_alpha: '' }; // Missing hashFunctions
      const paramsJson = JSON.stringify(invalidParams);

      // Act & Assert
      let error: Error | null = null;
      try {
        await contract.initSystem(mockContext as any, paramsJson);
      } catch (e) {
        error = e as Error;
      }

      expect(error).to.exist;
      expect(error!.message).to.include('Invalid parameters');
    });

    it('should reject malformed JSON for system parameters', async () => {
      let error: Error | null = null;
      try {
        await contract.initSystem(mockContext as any, '{invalidJson');
      } catch (e) {
        error = e as Error;
      }

      expect(error).to.exist;
      expect(error!.message).to.include('Invalid parameters');
    });

    it('should fail getSystemParams before initialization', async () => {
      let error: Error | null = null;
      try {
        await contract.getSystemParams(mockContext as any);
      } catch (e) {
        error = e as Error;
      }

      expect(error).to.exist;
      expect(error!.message).to.include('System not initialized');
    });
  });

  // ============================================================
  // TEST 1: User Registration - Duplicate Prevention
  // ============================================================

  describe('TEST 1: User Registration - Duplicate Prevention', () => {
    beforeEach(async () => {
      // Initialize system first
      const systemParams = createMockSystemParams();
      const paramsJson = JSON.stringify(systemParams);
      await contract.initSystem(mockContext as any, paramsJson);
    });

    it('should register a new user successfully', async () => {
      // Arrange
      const user = createMockUser('user1');
      const userJson = JSON.stringify(user);

      // Act
      await contract.registerUser(mockContext as any, userJson);

      // Assert
      const retrievedUser = await contract.getUser(mockContext as any, 'user1');
      expect(retrievedUser.userId).to.equal('user1');
      expect(retrievedUser.isRevoked).to.be.false;
      expect(retrievedUser.attributes).to.deep.equal(user.attributes);

      const userKey = mockContext.stub.createCompositeKey('USER', ['user1']);
      const rawState = mockContext.stub.getStateValue(userKey);
      expect(rawState).to.exist;
      const parsed = JSON.parse(rawState as string) as User;
      expect(parsed.userId).to.equal('user1');
      expect(parsed.isRevoked).to.be.false;
    });

    it('should FAIL when registering duplicate user', async () => {
      // Arrange
      const user = createMockUser('user1');
      const userJson = JSON.stringify(user);

      // Act - Register first time
      await contract.registerUser(mockContext as any, userJson);

      // Assert - Try to register again
      let error: Error | null = null;
      try {
        await contract.registerUser(mockContext as any, userJson);
      } catch (e) {
        error = e as Error;
      }

      expect(error).to.exist;
      expect(error!.message).to.include('already exists');
    });

    it('should reject invalid user data', async () => {
      // Arrange
      const invalidUser = { attributes: ['attr1'] }; // Missing required fields
      const userJson = JSON.stringify(invalidUser);

      // Act & Assert
      let error: Error | null = null;
      try {
        await contract.registerUser(mockContext as any, userJson);
      } catch (e) {
        error = e as Error;
      }

      expect(error).to.exist;
    });

    it('should reject malformed JSON user data', async () => {
      let error: Error | null = null;
      try {
        await contract.registerUser(mockContext as any, '{badJson');
      } catch (e) {
        error = e as Error;
      }

      expect(error).to.exist;
      expect(error!.message).to.include('Invalid user data');
    });

    it('should fail getUser for non-existent user', async () => {
      let error: Error | null = null;
      try {
        await contract.getUser(mockContext as any, 'missing');
      } catch (e) {
        error = e as Error;
      }

      expect(error).to.exist;
      expect(error!.message).to.include('User not found');
    });
  });

  // ============================================================
  // TEST 2: Public Key Overwrite Protection
  // ============================================================

  describe('TEST 2: Public Key Overwrite Protection', () => {
    beforeEach(async () => {
      // Initialize system and create a user
      const systemParams = createMockSystemParams();
      await contract.initSystem(mockContext as any, JSON.stringify(systemParams));

      const user = createMockUser('user1');
      await contract.registerUser(mockContext as any, JSON.stringify(user));
    });

    it('should store public key successfully', async () => {
      // Arrange
      const publicKey = createMockPublicKey('user1', 'AK1');
      const keyJson = JSON.stringify(publicKey);

      // Act
      await contract.storePublicKey(mockContext as any, keyJson);

      // Assert
      const retrievedKey = await contract.getPublicKey(mockContext as any, 'user1');
      expect(retrievedKey.userId).to.equal('user1');
      expect(retrievedKey.AK).to.equal('AK1');
      expect(retrievedKey.status).to.equal('ACTIVE');

      const dkpKey = mockContext.stub.createCompositeKey('DKP', ['user1']);
      const akIndexKey = mockContext.stub.createCompositeKey('AK_INDEX', ['AK1']);
      expect(mockContext.stub.getStateValue(dkpKey)).to.exist;
      expect(mockContext.stub.getStateValue(akIndexKey)).to.equal('user1');
    });

    it('should FAIL when trying to overwrite existing public key', async () => {
      // Arrange
      const publicKey = createMockPublicKey('user1', 'AK1');
      const keyJson = JSON.stringify(publicKey);

      // Act - Store first key
      await contract.storePublicKey(mockContext as any, keyJson);

      // Assert - Try to store another key for same user
      let error: Error | null = null;
      try {
        const newKey = { ...publicKey, AK: 'AK2' };
        await contract.storePublicKey(mockContext as any, JSON.stringify(newKey));
      } catch (e) {
        error = e as Error;
      }

      expect(error).to.exist;
      expect(error!.message).to.include('already exists');
    });

    it('should reject key for non-existent user', async () => {
      // Arrange
      const publicKey = createMockPublicKey('nonexistent', 'AK1');
      const keyJson = JSON.stringify(publicKey);

      // Act & Assert
      let error: Error | null = null;
      try {
        await contract.storePublicKey(mockContext as any, keyJson);
      } catch (e) {
        error = e as Error;
      }

      expect(error).to.exist;
      expect(error!.message).to.include('User not found');
    });

    it('should reject malformed JSON for public key', async () => {
      let error: Error | null = null;
      try {
        await contract.storePublicKey(mockContext as any, '{invalidJson');
      } catch (e) {
        error = e as Error;
      }

      expect(error).to.exist;
      expect(error!.message).to.include('Invalid key data');
    });

    it('should reject public key with missing required fields', async () => {
      const invalidKey = { userId: 'user1', AK: 'AK1' };
      let error: Error | null = null;
      try {
        await contract.storePublicKey(mockContext as any, JSON.stringify(invalidKey));
      } catch (e) {
        error = e as Error;
      }

      expect(error).to.exist;
      expect(error!.message).to.include('Invalid key data');
    });

    it('should fail getPublicKey for non-existent user', async () => {
      let error: Error | null = null;
      try {
        await contract.getPublicKey(mockContext as any, 'missing');
      } catch (e) {
        error = e as Error;
      }

      expect(error).to.exist;
      expect(error!.message).to.include('Key not found');
    });
  });

  // ============================================================
  // TEST 3: AK Collision Protection
  // ============================================================

  describe('TEST 3: AK Collision Protection', () => {
    beforeEach(async () => {
      // Initialize system and create two users
      const systemParams = createMockSystemParams();
      await contract.initSystem(mockContext as any, JSON.stringify(systemParams));

      const user1 = createMockUser('user1');
      const user2 = createMockUser('user2');
      await contract.registerUser(mockContext as any, JSON.stringify(user1));
      await contract.registerUser(mockContext as any, JSON.stringify(user2));
    });

    it('should store key with unique AK', async () => {
      // Arrange
      const publicKey1 = createMockPublicKey('user1', 'AK_unique_1');
      const keyJson1 = JSON.stringify(publicKey1);

      // Act
      await contract.storePublicKey(mockContext as any, keyJson1);

      // Assert
      const retrieved = await contract.getPublicKey(mockContext as any, 'user1');
      expect(retrieved.AK).to.equal('AK_unique_1');
    });

    it('should FAIL when storing key with SAME AK for different user', async () => {
      // Arrange
      const publicKey1 = createMockPublicKey('user1', 'COLLISION_AK');
      const publicKey2 = createMockPublicKey('user2', 'COLLISION_AK'); // Same AK!

      // Act - Store first key
      await contract.storePublicKey(mockContext as any, JSON.stringify(publicKey1));

      // Assert - Try to store key with same AK for different user
      let error: Error | null = null;
      try {
        await contract.storePublicKey(mockContext as any, JSON.stringify(publicKey2));
      } catch (e) {
        error = e as Error;
      }

      expect(error).to.exist;
      expect(error!.message).to.include('already exists');
    });
  });

  // ============================================================
  // TEST 4: Revocation Consistency
  // ============================================================

  describe('TEST 4: Revocation Consistency', () => {
    beforeEach(async () => {
      // Initialize system, create user, and store key
      const systemParams = createMockSystemParams();
      await contract.initSystem(mockContext as any, JSON.stringify(systemParams));

      const user = createMockUser('user1');
      await contract.registerUser(mockContext as any, JSON.stringify(user));

      const publicKey = createMockPublicKey('user1', 'AK1');
      await contract.storePublicKey(mockContext as any, JSON.stringify(publicKey));
    });

    it('should revoke user and update both user and key status', async () => {
      // Act - Revoke user
      await contract.revokeUser(mockContext as any, 'user1');

      // Assert - Verify user is revoked
      const revokedUser = await contract.getUser(mockContext as any, 'user1');
      expect(revokedUser.isRevoked).to.be.true;

      // Assert - Verify key is revoked
      const dkpKey = mockContext.stub.createCompositeKey('DKP', ['user1']);
      const revokedKeyRaw = mockContext.stub.getStateValue(dkpKey);
      expect(revokedKeyRaw).to.exist;
      const revokedKey = JSON.parse(revokedKeyRaw as string) as PublicKey;
      expect(revokedKey.status).to.equal('REVOKED');
    });

    it('should prevent revoked user from accessing system', async () => {
      // Act - Revoke user
      await contract.revokeUser(mockContext as any, 'user1');

      // Assert - Access validation should fail
      let error: Error | null = null;
      try {
        await contract.validateUserAccess(mockContext as any, 'user1');
      } catch (e) {
        error = e as Error;
      }

      expect(error).to.exist;
      expect(error!.message).to.include('revoked');
    });

    it('should handle revoking user without key gracefully', async () => {
      // Arrange
      const user2 = createMockUser('user2');
      await contract.registerUser(mockContext as any, JSON.stringify(user2));

      // Act - Revoke user2 (who has no key)
      await contract.revokeUser(mockContext as any, 'user2');

      // Assert - User should be revoked
      const revokedUser = await contract.getUser(mockContext as any, 'user2');
      expect(revokedUser.isRevoked).to.be.true;
    });

    it('should fail to revoke non-existent user', async () => {
      let error: Error | null = null;
      try {
        await contract.revokeUser(mockContext as any, 'missing');
      } catch (e) {
        error = e as Error;
      }

      expect(error).to.exist;
      expect(error!.message).to.include('User not found');
    });
  });

  // ============================================================
  // TEST 5: Access Validation
  // ============================================================

  describe('TEST 5: Access Validation', () => {
    beforeEach(async () => {
      // Initialize system, create user, and store key
      const systemParams = createMockSystemParams();
      await contract.initSystem(mockContext as any, JSON.stringify(systemParams));

      const user = createMockUser('user1');
      await contract.registerUser(mockContext as any, JSON.stringify(user));

      const publicKey = createMockPublicKey('user1', 'AK1');
      await contract.storePublicKey(mockContext as any, JSON.stringify(publicKey));
    });

    it('should allow valid user with active key to access system', async () => {
      // Act & Assert - Should not throw
      let error: Error | null = null;
      try {
        await contract.validateUserAccess(mockContext as any, 'user1');
      } catch (e) {
        error = e as Error;
      }

      expect(error).to.be.null;
    });

    it('should deny access for non-existent user', async () => {
      // Act & Assert
      let error: Error | null = null;
      try {
        await contract.validateUserAccess(mockContext as any, 'nonexistent');
      } catch (e) {
        error = e as Error;
      }

      expect(error).to.exist;
      expect(error!.message).to.include('User not found');
    });

    it('should deny access for revoked user', async () => {
      // Arrange
      await contract.revokeUser(mockContext as any, 'user1');

      // Act & Assert
      let error: Error | null = null;
      try {
        await contract.validateUserAccess(mockContext as any, 'user1');
      } catch (e) {
        error = e as Error;
      }

      expect(error).to.exist;
      expect(error!.message).to.include('revoked');
    });

    it('should deny access for user without active key', async () => {
      // Arrange
      const user2 = createMockUser('user2');
      await contract.registerUser(mockContext as any, JSON.stringify(user2));

      // Act & Assert
      let error: Error | null = null;
      try {
        await contract.validateUserAccess(mockContext as any, 'user2');
      } catch (e) {
        error = e as Error;
      }

      expect(error).to.exist;
      expect(error!.message).to.include('Key not found');
    });
  });

  // ============================================================
  // TEST 6: File Metadata Management + Query
  // ============================================================

  describe('TEST 6: File Metadata Management + Query', () => {
    beforeEach(async () => {
      // Initialize system and create a user
      const systemParams = createMockSystemParams();
      await contract.initSystem(mockContext as any, JSON.stringify(systemParams));

      const user = createMockUser('user1');
      await contract.registerUser(mockContext as any, JSON.stringify(user));
    });

    it('should store file metadata successfully', async () => {
      // Arrange
      const file = createMockFileMetadata('file1', 'user1', '(attr1 AND attr2)');
      const fileJson = JSON.stringify(file);

      // Act
      await contract.storeFileMetadata(mockContext as any, fileJson);

      // Assert
      const retrievedFile = await contract.getFile(mockContext as any, 'file1');
      expect(retrievedFile.fileId).to.equal('file1');
      expect(retrievedFile.ownerId).to.equal('user1');
      expect(retrievedFile.policy).to.equal('(attr1 AND attr2)');
        const fileKey = mockContext.stub.createCompositeKey('FILE', ['file1']);
        const ownerKey = mockContext.stub.createCompositeKey('OWNER_FILES', ['user1', 'file1']);
        expect(mockContext.stub.getStateValue(fileKey)).to.exist;
        expect(mockContext.stub.getStateValue(ownerKey)).to.equal('file1');
    });

    it('should retrieve file by ID', async () => {
      // Arrange
      const file = createMockFileMetadata('file1', 'user1');
      await contract.storeFileMetadata(mockContext as any, JSON.stringify(file));

      // Act
      const retrieved = await contract.getFile(mockContext as any, 'file1');

      // Assert
      expect(retrieved.fileId).to.equal('file1');
      expect(retrieved.fileHash).to.equal(`hash_file1`);
    });

    it('should retrieve all files owned by a user', async () => {
      // Arrange
      const user2 = createMockUser('user2');
      await contract.registerUser(mockContext as any, JSON.stringify(user2));

      const file1 = createMockFileMetadata('file1', 'user1');
      const file2 = createMockFileMetadata('file2', 'user1');
      const file3 = createMockFileMetadata('file3', 'user2'); // Different owner

      await contract.storeFileMetadata(mockContext as any, JSON.stringify(file1));
      await contract.storeFileMetadata(mockContext as any, JSON.stringify(file2));
      await contract.storeFileMetadata(mockContext as any, JSON.stringify(file3));

      // Act
      const userFiles = await contract.getFilesByOwner(mockContext as any, 'user1');

      // Assert
      expect(userFiles).to.have.lengthOf(2);
      expect(userFiles.map(f => f.fileId)).to.include('file1');
      expect(userFiles.map(f => f.fileId)).to.include('file2');
      expect(userFiles.map(f => f.fileId)).to.not.include('file3');
    });

    it('should prevent duplicate file registration', async () => {
      // Arrange
      const file = createMockFileMetadata('file1', 'user1');
      const fileJson = JSON.stringify(file);

      // Act - Store first time
      await contract.storeFileMetadata(mockContext as any, fileJson);

      // Assert - Try to store again
      let error: Error | null = null;
      try {
        await contract.storeFileMetadata(mockContext as any, fileJson);
      } catch (e) {
        error = e as Error;
      }

      expect(error).to.exist;
      expect(error!.message).to.include('already exists');
    });

    it('should reject file for non-existent owner', async () => {
      // Arrange
      const file = createMockFileMetadata('file1', 'nonexistent');
      const fileJson = JSON.stringify(file);

      // Act & Assert
      let error: Error | null = null;
      try {
        await contract.storeFileMetadata(mockContext as any, fileJson);
      } catch (e) {
        error = e as Error;
      }

      expect(error).to.exist;
      expect(error!.message).to.include('not found');
    });

      it('should reject malformed JSON for file metadata', async () => {
        let error: Error | null = null;
        try {
          await contract.storeFileMetadata(mockContext as any, '{badJson');
        } catch (e) {
          error = e as Error;
        }

        expect(error).to.exist;
        expect(error!.message).to.include('Invalid file data');
      });

      it('should reject file metadata with missing required fields', async () => {
        const invalidFile = { fileId: 'file1', ownerId: 'user1', policy: 'attr1' };
        let error: Error | null = null;
        try {
          await contract.storeFileMetadata(mockContext as any, JSON.stringify(invalidFile));
        } catch (e) {
          error = e as Error;
        }

        expect(error).to.exist;
        expect(error!.message).to.include('Invalid file data');
      });

      it('should fail getFile for non-existent file', async () => {
        let error: Error | null = null;
        try {
          await contract.getFile(mockContext as any, 'missing-file');
        } catch (e) {
          error = e as Error;
        }

        expect(error).to.exist;
        expect(error!.message).to.include('File not found');
      });

    it('should return empty list for user with no files', async () => {
      // Arrange
      const user2 = createMockUser('user2');
      await contract.registerUser(mockContext as any, JSON.stringify(user2));

      // Act
      const userFiles = await contract.getFilesByOwner(mockContext as any, 'user2');

      // Assert
      expect(userFiles).to.be.an('array');
      expect(userFiles).to.have.lengthOf(0);
    });
  });

  // ============================================================
  // TEST 7: Traceability (AK-based user lookup)
  // ============================================================

  describe('TEST 7: Traceability (AK-based user lookup)', () => {
    beforeEach(async () => {
      // Initialize system and create users with keys
      const systemParams = createMockSystemParams();
      await contract.initSystem(mockContext as any, JSON.stringify(systemParams));

      const user1 = createMockUser('user1');
      const user2 = createMockUser('user2');
      await contract.registerUser(mockContext as any, JSON.stringify(user1));
      await contract.registerUser(mockContext as any, JSON.stringify(user2));

      const key1 = createMockPublicKey('user1', 'AK_secure_001');
      const key2 = createMockPublicKey('user2', 'AK_secure_002');
      await contract.storePublicKey(mockContext as any, JSON.stringify(key1));
      await contract.storePublicKey(mockContext as any, JSON.stringify(key2));
    });

    it('should trace user by Access Key', async () => {
      // Act
      const userId = await contract.traceUserByAK(mockContext as any, 'AK_secure_001');

      // Assert
      expect(userId).to.equal('user1');
    });

    it('should trace different user by different AK', async () => {
      // Act
      const userId = await contract.traceUserByAK(mockContext as any, 'AK_secure_002');

      // Assert
      expect(userId).to.equal('user2');
    });

    it('should fail to trace non-existent AK', async () => {
      // Act & Assert
      let error: Error | null = null;
      try {
        await contract.traceUserByAK(mockContext as any, 'NONEXISTENT_AK');
      } catch (e) {
        error = e as Error;
      }

      expect(error).to.exist;
      expect(error!.message).to.include('AK not found');
    });
  });

  // ============================================================
  // TEST 8: Iterator Safety
  // ============================================================

  describe('TEST 8: Iterator Safety (Multiple Files Query)', () => {
    beforeEach(async () => {
      // Initialize system and create a user
      const systemParams = createMockSystemParams();
      await contract.initSystem(mockContext as any, JSON.stringify(systemParams));

      const user = createMockUser('user1');
      await contract.registerUser(mockContext as any, JSON.stringify(user));
    });

    it('should safely iterate over multiple files without crashing', async () => {
      // Arrange
      const fileCount = 10;

      // Store multiple files
      for (let i = 0; i < fileCount; i++) {
        const file = createMockFileMetadata(`file_${i}`, 'user1', `policy_${i}`);
        await contract.storeFileMetadata(mockContext as any, JSON.stringify(file));
      }

      // Act
      let error: Error | null = null;
      let retrievedFiles: FileMetadata[] = [];
      try {
        retrievedFiles = await contract.getFilesByOwner(mockContext as any, 'user1');
      } catch (e) {
        error = e as Error;
      }

      // Assert
      expect(error).to.be.null;
      expect(retrievedFiles).to.have.lengthOf(fileCount);
    });

    it('should return all files in correct order', async () => {
      // Arrange
      const files = Array.from({ length: 5 }, (_, i) =>
        createMockFileMetadata(`file_${i}`, 'user1', `policy_${i}`)
      );

      // Store all files
      for (const file of files) {
        await contract.storeFileMetadata(mockContext as any, JSON.stringify(file));
      }

      // Act
      const retrieved = await contract.getFilesByOwner(mockContext as any, 'user1');

      // Assert
      expect(retrieved).to.have.lengthOf(5);
      retrieved.forEach((file, index) => {
        expect(file.fileId).to.equal(`file_${index}`);
      });
    });

    it('should handle large number of files without memory leak', async () => {
      // Arrange
      const largeFileCount = 50;

      // Store many files
      for (let i = 0; i < largeFileCount; i++) {
        const file = createMockFileMetadata(`largefile_${i}`, 'user1', `policy_large_${i}`);
        await contract.storeFileMetadata(mockContext as any, JSON.stringify(file));
      }

      // Act
      let error: Error | null = null;
      let retrievedCount = 0;
      try {
        const files = await contract.getFilesByOwner(mockContext as any, 'user1');
        retrievedCount = files.length;
      } catch (e) {
        error = e as Error;
      }

      // Assert
      expect(error).to.be.null;
      expect(retrievedCount).to.equal(largeFileCount);
    });

    it('should properly close iterator even with empty results', async () => {
      // Arrange
      const user2 = createMockUser('user2');
      await contract.registerUser(mockContext as any, JSON.stringify(user2));

      // Act - Query user2 who has no files
      let error: Error | null = null;
      let files: FileMetadata[] = [];
      try {
        files = await contract.getFilesByOwner(mockContext as any, 'user2');
      } catch (e) {
        error = e as Error;
      }

      // Assert
      expect(error).to.be.null;
      expect(files).to.be.an('array');
      expect(files).to.have.lengthOf(0);
    });
  });

  // ============================================================
  // BONUS: Integration Tests
  // ============================================================

  describe('BONUS: Integration Tests', () => {
    it('should complete full user lifecycle', async () => {
      // Initialize system
      const systemParams = createMockSystemParams();
      await contract.initSystem(mockContext as any, JSON.stringify(systemParams));

      // Register user
      const user = createMockUser('alice');
      await contract.registerUser(mockContext as any, JSON.stringify(user));

      // Store public key
      const publicKey = createMockPublicKey('alice', 'AK_alice_001');
      await contract.storePublicKey(mockContext as any, JSON.stringify(publicKey));

      // Verify access
      await contract.validateUserAccess(mockContext as any, 'alice');

      // Store files
      const file1 = createMockFileMetadata('doc1', 'alice');
      const file2 = createMockFileMetadata('doc2', 'alice');
      await contract.storeFileMetadata(mockContext as any, JSON.stringify(file1));
      await contract.storeFileMetadata(mockContext as any, JSON.stringify(file2));

      // Retrieve files by owner
      const aliceFiles = await contract.getFilesByOwner(mockContext as any, 'alice');

      // Trace user by AK
      const tracedUser = await contract.traceUserByAK(mockContext as any, 'AK_alice_001');

      // Revoke user
      await contract.revokeUser(mockContext as any, 'alice');

      // Verify revocation
      let error: Error | null = null;
      try {
        await contract.validateUserAccess(mockContext as any, 'alice');
      } catch (e) {
        error = e as Error;
      }

      // Assert
      expect(aliceFiles).to.have.lengthOf(2);
      expect(tracedUser).to.equal('alice');
      expect(error).to.exist;
      expect(error!.message).to.include('revoked');
    });
  });
});

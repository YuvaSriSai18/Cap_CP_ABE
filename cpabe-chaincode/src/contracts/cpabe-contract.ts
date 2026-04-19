import { Context, Contract } from 'fabric-contract-api';
import { User } from '../models/user';
import { PublicKey } from '../models/publicKey';
import { FileMetadata } from '../models/file';
import { SystemParams } from '../models/system';
import { SearchIndexRecord, SearchNonceRecord } from '../models/searchIndex';

/**
 * CPABEContract - Hyperledger Fabric Chaincode for CP-ABE System
 *
 * This contract manages user identities, cryptographic keys, and file metadata
 * in a CP-ABE (Ciphertext-Policy Attribute-Based Encryption) system.
 *
 * Key responsibilities:
 * - User registration and revocation management
 * - Public key (DKp) storage and lifecycle management
 * - File metadata storage and access control
 * - System parameter initialization and retrieval
 * - Traceability through AK (Access Key) tracking
 *
 * IMPORTANT: This contract does NOT perform encryption/decryption or CP-ABE math.
 * It only manages metadata and enforces access control policies.
 */
export class CPABEContract extends Contract {
  private readonly adminMSP = 'Org1MSP';
  private readonly userMSPs = Array.from({ length: 20 }, (_, index) => `Org${index + 1}MSP`).filter((msp) => msp !== 'Org1MSP');
  private readonly allMSPs = ['Org1MSP', ...this.userMSPs];

  private assertMSP(ctx: Context, allowedMSPs: string[]): string {
    const mspId = ctx?.clientIdentity?.getMSPID?.();

    if (!mspId) {
      throw new Error('Unauthorized MSP: unknown');
    }

    if (!allowedMSPs.includes(mspId)) {
      throw new Error(`Unauthorized MSP: ${mspId}`);
    }

    return mspId;
  }

  private getRole(ctx: Context): string | null {
    const getAttributeValue = (ctx?.clientIdentity as { getAttributeValue?: (name: string) => string | null })
      ?.getAttributeValue;

    if (typeof getAttributeValue !== 'function') {
      return null;
    }

    const role = getAttributeValue.call(ctx.clientIdentity, 'role');
    return role || null;
  }

  private assertRole(ctx: Context, allowedRoles: string[]): void {
    const role = this.getRole(ctx);

    if (!role) {
      throw new Error('Unauthorized role: unknown');
    }

    if (!allowedRoles.includes(role)) {
      throw new Error(`Unauthorized role: ${role}`);
    }
  }

  private assertAdmin(ctx: Context): void {
    const mspId = this.assertMSP(ctx, [this.adminMSP]);
    const role = this.getRole(ctx);
    if (!role && mspId === this.adminMSP) {
      return;
    }
    this.assertRole(ctx, ['admin']);
  }

  private assertOwnerOrAdmin(ctx: Context, ownerMSP?: string): void {
    const callerMSP = this.assertMSP(ctx, this.allMSPs);

    if (callerMSP === this.adminMSP) {
      const role = this.getRole(ctx);
      if (!role) {
        return;
      }
      this.assertRole(ctx, ['admin']);
      return;
    }

    if (!ownerMSP || ownerMSP !== callerMSP) {
      throw new Error(`Unauthorized MSP: ${callerMSP}`);
    }
  }

  private async getUserRecord(ctx: Context, userId: string): Promise<User> {
    const userKey = ctx.stub.createCompositeKey('USER', [userId]);
    const userState = await ctx.stub.getState(userKey);
    if (!userState || userState.length === 0) {
      throw new Error(`User not found: ${userId}`);
    }
    return JSON.parse(userState.toString()) as User;
  }

  private async getFileRecord(ctx: Context, fileId: string): Promise<FileMetadata> {
    const fileKey = ctx.stub.createCompositeKey('FILE', [fileId]);
    const fileState = await ctx.stub.getState(fileKey);
    if (!fileState || fileState.length === 0) {
      throw new Error(`File not found: ${fileId}`);
    }
    return JSON.parse(fileState.toString()) as FileMetadata;
  }
  /**
   * Initialize the CP-ABE system with public parameters
   *
   * @param ctx - Fabric transaction context
   * @param paramsJson - JSON string containing SystemParams
   * @throws "System already initialized" if params already exist
   * @throws "Invalid parameters" if parsing fails
   */
  async initSystem(ctx: Context, paramsJson: string): Promise<void> {
    // Check if system is already initialized
    const systemKey = ctx.stub.createCompositeKey('SYSTEM', ['params']);
    const existingSystemState = await ctx.stub.getState(systemKey);

    if (existingSystemState && existingSystemState.length > 0) {
      throw new Error('System already initialized');
    }

    try {
      const params: SystemParams = JSON.parse(paramsJson);

      // Validate required fields
      if (!params.g || !params.e_gg_alpha || !Array.isArray(params.hashFunctions)) {
        throw new Error('Invalid parameters: missing required fields');
      }

      // Add creation timestamp if not provided
      if (!params.createdAt) {
        params.createdAt = new Date().toISOString();
      }

      // Store system parameters
      await ctx.stub.putState(systemKey, Buffer.from(JSON.stringify(params)));

      // Emit event for audit trail
      ctx.stub.setEvent('SystemInitialized', Buffer.from(JSON.stringify(params)));
    } catch (error) {
      throw new Error(`Invalid parameters: ${error instanceof Error ? error.message : String(error)}`);
    }
  }

  /**
   * Retrieve the CP-ABE system public parameters
   *
   * @param ctx - Fabric transaction context
   * @returns SystemParams object
   * @throws "System not initialized" if params don't exist
   */
  async getSystemParams(ctx: Context): Promise<SystemParams> {
    const systemKey = ctx.stub.createCompositeKey('SYSTEM', ['params']);
    const systemState = await ctx.stub.getState(systemKey);

    if (!systemState || systemState.length === 0) {
      throw new Error('System not initialized');
    }

    return JSON.parse(systemState.toString()) as SystemParams;
  }

  /**
   * Register a new user in the system
   *
   * @param ctx - Fabric transaction context
   * @param userJson - JSON string containing User data
   * @throws "User already exists" if user is already registered
   * @throws "Invalid user data" if parsing fails or required fields missing
   */
  async registerUser(ctx: Context, userJson: string): Promise<void> {
    this.assertAdmin(ctx);
    try {
      const user: User = JSON.parse(userJson);

      // Validate required fields
      if (!user.userId || !user.certificate) {
        throw new Error('Missing required fields: userId, certificate');
      }

      // Check if user already exists
      const userKey = ctx.stub.createCompositeKey('USER', [user.userId]);
      const existingUser = await ctx.stub.getState(userKey);

      if (existingUser && existingUser.length > 0) {
        throw new Error(`User ${user.userId} already exists`);
      }

      // Initialize default values
      user.isRevoked = false;
      if (!user.attributes) {
        user.attributes = [];
      }
      if (!user.keyVersion) {
        user.keyVersion = 1;
      }
      if (!user.createdAt) {
        user.createdAt = new Date().toISOString();
      }

      // Store user
      await ctx.stub.putState(userKey, Buffer.from(JSON.stringify(user)));

      // Emit event for audit trail
      ctx.stub.setEvent('UserRegistered', Buffer.from(JSON.stringify({ userId: user.userId, createdAt: user.createdAt })));
    } catch (error) {
      if (error instanceof Error && error.message.includes('already exists')) {
        throw error;
      }
      throw new Error(`Invalid user data: ${error instanceof Error ? error.message : String(error)}`);
    }
  }

  /**
   * Retrieve user information
   *
   * @param ctx - Fabric transaction context
   * @param userId - The user's ID
   * @returns User object
   * @throws "User not found" if user doesn't exist
   */
  async getUser(ctx: Context, userId: string): Promise<User> {
    this.assertMSP(ctx, this.allMSPs);
    return this.getUserRecord(ctx, userId);
  }

  /**
   * Store a public key (DKp) for a user
   *
   * @param ctx - Fabric transaction context
   * @param publicKeyJson - JSON string containing PublicKey data
   * @throws "User not found" if user doesn't exist
   * @throws "Invalid key data" if parsing fails or required fields missing
   */
  async storePublicKey(ctx: Context, publicKeyJson: string): Promise<void> {
    this.assertAdmin(ctx);
    try {
      const publicKey: PublicKey = JSON.parse(publicKeyJson);

      // Validate required fields
      if (!publicKey.userId || !publicKey.AK || !publicKey.K || !publicKey.L) {
        throw new Error('Missing required fields: userId, AK, K, L');
      }

      // Check if user exists
      await this.getUserRecord(ctx, publicKey.userId);

      // Set default status and timestamp
      publicKey.status = 'ACTIVE';
      if (!publicKey.keyVersion) {
        publicKey.keyVersion = 1;
      }
      if (!publicKey.createdAt) {
        publicKey.createdAt = new Date().toISOString();
      }
      if (!publicKey.attributes) {
        publicKey.attributes = {};
      }

      // Store the public key under DKP composite key
      const dkpKey = ctx.stub.createCompositeKey('DKP', [publicKey.userId]);
      const existingKey = await ctx.stub.getState(dkpKey);

      if (existingKey && existingKey.length > 0) {
        throw new Error(`Public key already exists for user ${publicKey.userId}. Revoke existing key first.`);
      }

      await ctx.stub.putState(dkpKey, Buffer.from(JSON.stringify(publicKey)));

      // Create AK index for traceability (AK_INDEX::AK -> userId)
      const akIndexKey = ctx.stub.createCompositeKey('AK_INDEX', [publicKey.AK]);
      const existingAK = await ctx.stub.getState(akIndexKey);

      if (existingAK && existingAK.length > 0) {
        throw new Error(`Access Key ${publicKey.AK} already exists in the system`);
      }

      await ctx.stub.putState(akIndexKey, Buffer.from(publicKey.userId));

      // Emit event for audit trail
      ctx.stub.setEvent('PublicKeyStored', Buffer.from(JSON.stringify({ userId: publicKey.userId, AK: publicKey.AK, createdAt: publicKey.createdAt })));
    } catch (error) {
      if (error instanceof Error && error.message.includes('User not found')) {
        throw error;
      }
      throw new Error(`Invalid key data: ${error instanceof Error ? error.message : String(error)}`);
    }
  }

  /**
   * Retrieve a user's public key (DKp)
   *
   * @param ctx - Fabric transaction context
   * @param userId - The user's ID
   * @returns PublicKey object
   * @throws "Key not found" if key doesn't exist
   */
  async getPublicKey(ctx: Context, userId: string): Promise<PublicKey> {
    this.assertMSP(ctx, this.allMSPs);
    const dkpKey = ctx.stub.createCompositeKey('DKP', [userId]);
    const keyState = await ctx.stub.getState(dkpKey);

    if (!keyState || keyState.length === 0) {
      throw new Error(`Key not found: ${userId}`);
    }

    const key = JSON.parse(keyState.toString()) as PublicKey;
    const user = await this.getUserRecord(ctx, userId);

    if (user.isRevoked) {
      throw new Error(`Access denied: User ${userId} is revoked`);
    }

    if (key.status !== 'ACTIVE') {
      throw new Error(`Access denied: Key revoked for user ${userId}`);
    }

    return key;
  }

  /**
   * Store file metadata in the blockchain
   *
   * @param ctx - Fabric transaction context
   * @param fileJson - JSON string containing FileMetadata
   * @throws "Owner not found" if file owner doesn't exist
   * @throws "File already exists" if file is already registered
   * @throws "Invalid file data" if parsing fails or required fields missing
   */
  async storeFileMetadata(ctx: Context, fileJson: string): Promise<void> {
    const callerMSP = this.assertMSP(ctx, this.allMSPs);
    try {
      const file: FileMetadata = JSON.parse(fileJson);

      // Validate required fields
      if (!file.fileId || !file.ownerId || !file.policy || !file.fileHash || !file.storagePath) {
        throw new Error('Missing required fields: fileId, ownerId, policy, fileHash, storagePath');
      }

      // Check if owner exists
      await this.getUserRecord(ctx, file.ownerId);

      // Check if file already exists
      const fileKey = ctx.stub.createCompositeKey('FILE', [file.fileId]);
      const existingFile = await ctx.stub.getState(fileKey);

      if (existingFile && existingFile.length > 0) {
        throw new Error(`File already exists: ${file.fileId}`);
      }

      // Bind owner MSP to the caller to prevent spoofing
      file.ownerMSP = callerMSP;

      // Add creation timestamp if not provided
      if (!file.createdAt) {
        file.createdAt = new Date().toISOString();
      }
      if (!file.keyVersion) {
        file.keyVersion = 1;
      }
      if (!file.ciphertextVersion) {
        file.ciphertextVersion = 'cpabe-hybrid-v1';
      }
      if (!file.integrityHashAlg) {
        file.integrityHashAlg = 'sha256';
      }

      // Store file metadata
      await ctx.stub.putState(fileKey, Buffer.from(JSON.stringify(file)));

      // Create owner index for fast lookup (OWNER_FILES::ownerID::fileID)
      const ownerFileKey = ctx.stub.createCompositeKey('OWNER_FILES', [file.ownerId, file.fileId]);
      await ctx.stub.putState(ownerFileKey, Buffer.from(file.fileId));

      // Emit event for audit trail
      ctx.stub.setEvent('FileMetadataStored', Buffer.from(JSON.stringify({ fileId: file.fileId, ownerId: file.ownerId, createdAt: file.createdAt })));
    } catch (error) {
      if (error instanceof Error && (error.message.includes('not found') || error.message.includes('already exists'))) {
        throw error;
      }
      throw new Error(`Invalid file data: ${error instanceof Error ? error.message : String(error)}`);
    }
  }

  /**
   * Retrieve file metadata by file ID
   *
   * @param ctx - Fabric transaction context
   * @param fileId - The file's ID
   * @returns FileMetadata object
   * @throws "File not found" if file doesn't exist
   */
  async getFile(ctx: Context, fileId: string): Promise<FileMetadata> {
    this.assertMSP(ctx, this.allMSPs);
    const file = await this.getFileRecord(ctx, fileId);
    this.assertOwnerOrAdmin(ctx, file.ownerMSP);
    return file;
  }

  /**
   * Retrieve all files owned by a specific user
   *
   * Uses composite key range query for efficient lookup
   *
   * @param ctx - Fabric transaction context
   * @param ownerId - The owner's user ID
   * @returns Array of FileMetadata objects
   */
  async getFilesByOwner(ctx: Context, ownerId: string): Promise<FileMetadata[]> {
    const callerMSP = this.assertMSP(ctx, this.allMSPs);
    // Create range query using partial composite key
    const startKey = ctx.stub.createCompositeKey('OWNER_FILES', [ownerId, '']);
    const endKey = ctx.stub.createCompositeKey('OWNER_FILES', [ownerId, '\udbff\udfff']); // max unicode char

    const iterator = await ctx.stub.getStateByRange(startKey, endKey);
    const files: FileMetadata[] = [];

    try {
      let result = await iterator.next();
      while (!result.done) {
        const compositeKey = ctx.stub.splitCompositeKey(result.value.key);

        // Extract fileId from composite key (second element after ownerId)
        if (compositeKey.objectType === 'OWNER_FILES' && compositeKey.attributes.length >= 2) {
          const fileId = compositeKey.attributes[1];

          try {
            // Retrieve full file metadata
            const file = await this.getFileRecord(ctx, fileId);

            if (callerMSP !== this.adminMSP) {
              if (!file.ownerMSP || file.ownerMSP !== callerMSP) {
                throw new Error(`Unauthorized MSP: ${callerMSP}`);
              }
            }
            files.push(file);
          } catch (error) {
            if (error instanceof Error && error.message.includes('Unauthorized MSP')) {
              throw error;
            }
            // Log but continue to next file
            console.error(`Error retrieving file ${fileId}:`, error instanceof Error ? error.message : String(error));
          }
        }

        result = await iterator.next();
      }
    } finally {
      await iterator.close();
    }

    return files;
  }

  /**
   * Validate if a user has access to the system
   *
   * Checks:
   * - User exists
   * - User is not revoked
   * - User has an active public key (DKp)
   *
   * @param ctx - Fabric transaction context
   * @param userId - The user's ID
   * @throws "User not found" if user doesn't exist
   * @throws "Access denied" if user is revoked or key is not ACTIVE
   */
  async validateUserAccess(ctx: Context, userId: string): Promise<void> {
    this.assertMSP(ctx, this.allMSPs);
    // Check if user exists
    const user = await this.getUserRecord(ctx, userId);

    // Check if user is revoked
    if (user.isRevoked) {
      throw new Error(`Access denied: User ${userId} is revoked`);
    }

    // Check if user has active key
    const publicKey = await this.getPublicKey(ctx, userId);

    if (publicKey.status !== 'ACTIVE') {
      throw new Error(`Key inactive: User ${userId} key status is ${publicKey.status}`);
    }
  }

  /**
   * Revoke a user and their associated keys
   *
   * Sets the user's revoked flag to true and updates the key status to REVOKED
   *
   * @param ctx - Fabric transaction context
   * @param userId - The user's ID to revoke
   * @throws "User not found" if user doesn't exist
   */
  async revokeUser(ctx: Context, userId: string): Promise<void> {
    this.assertAdmin(ctx);
    // Get and update user
    const user = await this.getUserRecord(ctx, userId);

    // Get and update associated key without revocation checks
    let keyRevoked = false;
    const dkpKey = ctx.stub.createCompositeKey('DKP', [userId]);
    const keyState = await ctx.stub.getState(dkpKey);

    if (keyState && keyState.length > 0) {
      const publicKey = JSON.parse(keyState.toString()) as PublicKey;
      publicKey.status = 'REVOKED';
      await ctx.stub.putState(dkpKey, Buffer.from(JSON.stringify(publicKey)));
      keyRevoked = true;
    }

    user.isRevoked = true;
    user.keyVersion = (user.keyVersion || 1) + 1;
    const userKey = ctx.stub.createCompositeKey('USER', [user.userId]);
    await ctx.stub.putState(userKey, Buffer.from(JSON.stringify(user)));

    // Emit event for audit trail
    ctx.stub.setEvent('UserRevoked', Buffer.from(JSON.stringify({ userId, revokedAt: new Date().toISOString(), keyRevoked })));
  }

  /**
   * Trace and identify a user by their Access Key (AK)
   *
   * This provides traceability of keys for audit and forensics purposes
   *
   * @param ctx - Fabric transaction context
   * @param AK - The Access Key to trace
   * @returns The userId associated with this AK
   * @throws "AK not found" if AK doesn't exist in the index
   */
  async traceUserByAK(ctx: Context, AK: string): Promise<string> {
    this.assertAdmin(ctx);
    const akIndexKey = ctx.stub.createCompositeKey('AK_INDEX', [AK]);
    const userIdState = await ctx.stub.getState(akIndexKey);

    if (!userIdState || userIdState.length === 0) {
      throw new Error(`AK not found: ${AK}`);
    }

    return userIdState.toString();
  }

  async storeSearchIndex(ctx: Context, entryJson: string): Promise<void> {
    this.assertMSP(ctx, this.allMSPs);
    const entry = JSON.parse(entryJson) as SearchIndexRecord;
    if (!entry.fileId || !entry.keywordDigest || !entry.policy) {
      throw new Error('Missing required fields: fileId, keywordDigest, policy');
    }
    await this.getFileRecord(ctx, entry.fileId);
    if (!entry.keyVersion) {
      entry.keyVersion = 1;
    }
    if (!entry.ciphertextVersion) {
      entry.ciphertextVersion = 'cpabe-hybrid-v1';
    }
    if (!entry.createdAt) {
      entry.createdAt = new Date().toISOString();
    }
    const key = ctx.stub.createCompositeKey('SEARCH_INDEX', [entry.keywordDigest, entry.fileId]);
    await ctx.stub.putState(key, Buffer.from(JSON.stringify(entry)));
  }

  async getSearchIndexByFile(ctx: Context, fileId: string): Promise<SearchIndexRecord[]> {
    this.assertMSP(ctx, this.allMSPs);
    const iterator = await ctx.stub.getStateByRange(
      ctx.stub.createCompositeKey('SEARCH_INDEX', ['', fileId]),
      ctx.stub.createCompositeKey('SEARCH_INDEX', ['\udbff\udfff', fileId]),
    );
    const entries: SearchIndexRecord[] = [];
    try {
      let result = await iterator.next();
      while (!result.done) {
        const entry = JSON.parse(Buffer.from(result.value.value).toString()) as SearchIndexRecord;
        if (entry.fileId === fileId) {
          entries.push(entry);
        }
        result = await iterator.next();
      }
    } finally {
      await iterator.close();
    }
    return entries;
  }

  async listSearchIndexes(ctx: Context): Promise<SearchIndexRecord[]> {
    this.assertAdmin(ctx);
    const iterator = await ctx.stub.getStateByRange(
      ctx.stub.createCompositeKey('SEARCH_INDEX', ['']),
      ctx.stub.createCompositeKey('SEARCH_INDEX', ['\udbff\udfff']),
    );
    const entries: SearchIndexRecord[] = [];
    try {
      let result = await iterator.next();
      while (!result.done) {
        entries.push(JSON.parse(Buffer.from(result.value.value).toString()) as SearchIndexRecord);
        result = await iterator.next();
      }
    } finally {
      await iterator.close();
    }
    return entries;
  }

  async registerSearchNonce(ctx: Context, nonceJson: string): Promise<void> {
    this.assertMSP(ctx, this.allMSPs);
    const record = JSON.parse(nonceJson) as SearchNonceRecord;
    if (!record.userId || !record.nonce || !record.timestamp || !record.keywordDigest) {
      throw new Error('Missing required fields: userId, nonce, timestamp, keywordDigest');
    }
    await this.validateUserAccess(ctx, record.userId);
    const key = ctx.stub.createCompositeKey('SEARCH_NONCE', [record.userId, record.nonce]);
    const existing = await ctx.stub.getState(key);
    if (existing && existing.length > 0) {
      throw new Error(`Nonce already registered: ${record.nonce}`);
    }
    record.createdAt = new Date().toISOString();
    record.consumed = false;
    await ctx.stub.putState(key, Buffer.from(JSON.stringify(record)));
  }

  async searchByTrapdoor(ctx: Context, requestJson: string): Promise<string> {
    this.assertMSP(ctx, this.allMSPs);
    const request = JSON.parse(requestJson) as {
      userId: string;
      nonce: string;
      timestamp: string;
      keywordDigest: string;
      padTo?: number;
    };

    if (!request.userId || !request.nonce || !request.timestamp || !request.keywordDigest) {
      throw new Error('Missing required fields: userId, nonce, timestamp, keywordDigest');
    }

    await this.validateUserAccess(ctx, request.userId);

    const nonceKey = ctx.stub.createCompositeKey('SEARCH_NONCE', [request.userId, request.nonce]);
    const nonceState = await ctx.stub.getState(nonceKey);
    if (!nonceState || nonceState.length === 0) {
      throw new Error(`Search nonce not registered: ${request.nonce}`);
    }

    const nonceRecord = JSON.parse(nonceState.toString()) as SearchNonceRecord;
    if (nonceRecord.consumed) {
      throw new Error(`Search nonce already consumed: ${request.nonce}`);
    }
    nonceRecord.consumed = true;
    await ctx.stub.putState(nonceKey, Buffer.from(JSON.stringify(nonceRecord)));

    const startKey = ctx.stub.createCompositeKey('SEARCH_INDEX', [request.keywordDigest, '']);
    const endKey = ctx.stub.createCompositeKey('SEARCH_INDEX', [request.keywordDigest, '\udbff\udfff']);
    const iterator = await ctx.stub.getStateByRange(startKey, endKey);
    const matches: Array<Record<string, unknown>> = [];
    const seen = new Set<string>();
    try {
      let result = await iterator.next();
      while (!result.done) {
        const entry = JSON.parse(Buffer.from(result.value.value).toString()) as SearchIndexRecord;
        if (!seen.has(entry.fileId)) {
          const file = await this.getFileRecord(ctx, entry.fileId);
          matches.push({
            fileId: file.fileId,
            ownerId: file.ownerId,
            fileName: file.fileName,
            policy: file.policy,
            fileHash: file.fileHash,
            storagePath: file.storagePath,
            cid: file.cid,
            storageBackend: file.storageBackend,
            isDecoy: false,
          });
          seen.add(entry.fileId);
        }
        result = await iterator.next();
      }
    } finally {
      await iterator.close();
    }

    const requestedPad = Math.max(matches.length, Number(request.padTo || 0));
    if (requestedPad > matches.length) {
      const allFiles = await this.getFilesByOwner(ctx, request.userId).catch(async () => {
        const iteratorAll = await ctx.stub.getStateByRange(
          ctx.stub.createCompositeKey('FILE', ['']),
          ctx.stub.createCompositeKey('FILE', ['\udbff\udfff']),
        );
        const files: FileMetadata[] = [];
        try {
          let result = await iteratorAll.next();
          while (!result.done) {
            files.push(JSON.parse(Buffer.from(result.value.value).toString()) as FileMetadata);
            result = await iteratorAll.next();
          }
        } finally {
          await iteratorAll.close();
        }
        return files;
      });

      for (const file of allFiles) {
        if (matches.length >= requestedPad) {
          break;
        }
        if (seen.has(file.fileId)) {
          continue;
        }
        matches.push({
          fileId: file.fileId,
          ownerId: file.ownerId,
          fileName: file.fileName,
          policy: file.policy,
          fileHash: file.fileHash,
          storagePath: file.storagePath,
          cid: file.cid,
          storageBackend: file.storageBackend,
          isDecoy: true,
        });
        seen.add(file.fileId);
      }
    }

    return JSON.stringify({
      results: matches,
      paddedTo: requestedPad,
    });
  }

  async getRevocationStatus(ctx: Context, userId: string): Promise<string> {
    this.assertMSP(ctx, this.allMSPs);
    const user = await this.getUserRecord(ctx, userId);
    return JSON.stringify({
      userId: user.userId,
      isRevoked: user.isRevoked,
      keyVersion: user.keyVersion || 1,
    });
  }
}

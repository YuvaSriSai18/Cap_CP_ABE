export interface SearchIndexEntry {
  fileId: string;
  policy: string;
  keywordDigest: string;
  keyVersion?: number;
  ciphertextVersion?: string;
  createdAt: string;
}

export interface SearchIndexRecord extends SearchIndexEntry {}

export interface SearchNonceRecord {
  userId: string;
  nonce: string;
  timestamp: string;
  keywordDigest: string;
  consumed: boolean;
  createdAt: string;
}

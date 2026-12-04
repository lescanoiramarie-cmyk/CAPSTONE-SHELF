import { test } from 'node:test';
import assert from 'node:assert/strict';
import { getLibraryBorrowingAccess } from './libraryBorrowingAccess.js';

test('exclusive library requests require a signed-in visitor registered with that library', () => {
  const base = { policy: 'members_only', bookLibraryId: 'library-a' };
  assert.equal(getLibraryBorrowingAccess({ ...base, user: null }), 'sign_in');
  assert.equal(getLibraryBorrowingAccess({ ...base, user: { id: 'v1', role: 'visitor', libraryId: 'library-a' } }), 'eligible');
  assert.equal(getLibraryBorrowingAccess({ ...base, user: { id: 'v2', role: 'visitor', libraryId: 'library-b' } }), 'restricted');
  assert.equal(getLibraryBorrowingAccess({ ...base, user: { id: 'v3', role: 'visitor' } }), 'restricted');
  assert.equal(getLibraryBorrowingAccess({ ...base, user: { id: 's1', role: 'subadmin', libraryId: 'library-a' } }), 'restricted');
  assert.equal(getLibraryBorrowingAccess({ ...base, user: { id: 'v1', role: 'visitor', libraryId: 'library-b' }, visitorLibraryId: 'library-a' }), 'eligible');
});

test('open libraries retain their existing sign-in flow', () => {
  assert.equal(getLibraryBorrowingAccess({ policy: 'open', user: null }), 'open');
});

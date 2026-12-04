export function getLibraryBorrowingAccess({ policy, user, visitorLibraryId, bookLibraryId }) {
  if (policy !== 'members_only') return 'open';
  if (!user?.id) return 'sign_in';
  const registeredLibraryId = visitorLibraryId ?? user.libraryId;
  if (user.role !== 'visitor' || !registeredLibraryId || !bookLibraryId) return 'restricted';
  return String(registeredLibraryId) === String(bookLibraryId) ? 'eligible' : 'restricted';
}

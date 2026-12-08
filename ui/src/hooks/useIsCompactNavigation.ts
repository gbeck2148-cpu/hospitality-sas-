import { useEffect, useState } from 'react';

const COMPACT_NAVIGATION_QUERY = '(max-width: 1023px)';

export function useIsCompactNavigation() {
  const [isCompact, setIsCompact] = useState(
    () => window.matchMedia(COMPACT_NAVIGATION_QUERY).matches,
  );

  useEffect(() => {
    const mediaQuery = window.matchMedia(COMPACT_NAVIGATION_QUERY);
    const update = (event: MediaQueryListEvent) => setIsCompact(event.matches);
    mediaQuery.addEventListener('change', update);
    return () => mediaQuery.removeEventListener('change', update);
  }, []);

  return isCompact;
}

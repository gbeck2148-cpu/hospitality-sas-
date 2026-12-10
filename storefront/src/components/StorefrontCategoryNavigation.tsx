import { Link, useLocation } from 'react-router-dom';
import { useStorefrontSettings } from '../hooks/useStorefrontSettings';

type StorefrontCategory = 'food' | 'hotel' | 'tours';

export function StorefrontCategoryNavigation({ active }: { active?: StorefrontCategory }) {
  const { pathname, hash } = useLocation();
  const { services, servicesError } = useStorefrontSettings();

  if (!services) {
    return (
      <div className="border-b px-4 py-3 sm:px-6">
        <p role={servicesError ? 'alert' : 'status'} className="text-sm text-gray-600">
          {servicesError ? `Service categories could not be loaded: ${servicesError}` : 'Loading service categories…'}
        </p>
      </div>
    );
  }

  const links: { id: StorefrontCategory; label: string; to: string }[] = [];
  if (services.foodAndDrink) links.push({ id: 'food', label: 'Food & drink', to: '/' });
  else if (services.diningReservations) links.push({ id: 'food', label: 'Dining', to: '/reservations#dining-category' });
  if (services.hotelReservations) links.push({ id: 'hotel', label: 'Hotels', to: '/reservations#hotel-category' });
  if (services.tourPackages) links.push({ id: 'tours', label: 'Tours', to: '/tours' });

  if (links.length === 0) {
    return (
      <div className="border-b px-4 py-3 sm:px-6">
        <p className="text-sm text-gray-600">No customer services are currently available.</p>
      </div>
    );
  }

  const currentCategory = active ?? (
    pathname === '/tours' ? 'tours'
      : pathname === '/reservations' ? (hash.includes('hotel-category') ? 'hotel' : 'food')
        : 'food'
  );

  return (
    <nav aria-label="Storefront categories" className="border-b px-4 sm:px-6">
      <div className="mx-auto flex max-w-7xl gap-2 overflow-x-auto py-3">
        {links.map(link => (
          <Link
            key={link.id}
            to={link.to}
            aria-current={currentCategory === link.id ? 'page' : undefined}
            className={`shrink-0 rounded-full border px-4 py-2 text-sm font-medium transition-colors focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-600 ${
              currentCategory === link.id
                ? 'border-brand-700 bg-brand-700 text-white'
                : 'border-gray-200 text-gray-700 hover:border-brand-300 hover:bg-brand-50 hover:text-brand-800'
            }`}
          >
            {link.label}
          </Link>
        ))}
      </div>
    </nav>
  );
}

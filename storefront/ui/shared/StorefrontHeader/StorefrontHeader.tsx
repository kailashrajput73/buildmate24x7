import { useEffect, useState, type RefObject } from 'react';
import { useNavigate } from '@/ui/router';
import { api } from '@/lib/api';
import { useSession } from '../../session/SessionContext';
import { AppRoutes } from '../../routes/appRoutes';
import { useCart } from '../../session/CartContext';
import { useWishlist } from '../../services/wishlist/wishlist';
import mock from './StorefrontHeader.mock.json';
import {
  Header,
  HeaderInner,
  Brand,
  BrandMark,
  BrandText,
  BrandName,
  SearchPill,
  SearchInputShell,
  HeaderActions,
  AccountButton,
  CartButton,
  CartBadge,
  NotificationBadge,
} from './StorefrontHeader.styles';

const { _brand, _searchPlaceholder, _accountLabel, _rewardPoints, _notificationCount, _tooltips } =
  mock;

const capBadge = (n: number, max: number) => (n > max ? `${max}+` : `${n}`);

interface StorefrontHeaderProps {
  /** Hidden below `md` — for pages whose mobile layout keeps the Flutter app bar. */
  webOnly?: boolean;
  /** Sticks to the top of the viewport (off for fixed-height shells that scroll inside). */
  sticky?: boolean;
  /** Turns the navigation pill into the active search input for the search page. */
  search?: { value: string; onChange: (value: string) => void; loading?: boolean; inputRef?: RefObject<HTMLInputElement> };
  /** Keeps the current category when search is opened from a category page. */
  searchCategoryId?: number;
}

/**
 * The app-wide web header: navy bar with the BuildMate brand, search, account
 * rewards, cart, wishlist and notifications. Every web page renders this one so the chrome stays identical.
 */
export function StorefrontHeader({ webOnly, sticky = true, search, searchCategoryId }: StorefrontHeaderProps) {
  const navigate = useNavigate();
  const { items } = useCart();
  const { isLoggedIn, isPartner, user, ready } = useSession();
  const count = items.length;
  const searchHref = searchCategoryId == null ? AppRoutes.search : `${AppRoutes.search}?categoryId=${searchCategoryId}`;
  const saved = useWishlist().length;
  // Unread notifications for a signed-in customer or partner (the kit showed a fixed demo number).
  const [unread, setUnread] = useState(0);
  useEffect(() => {
    if (!isLoggedIn) { setUnread(0); return; }
    let live = true;
    api<{ count: number } | number>('/api/account/notifications/unread-count')
      .then((r) => { if (live) setUnread(typeof r === 'number' ? r : r.count); })
      .catch(() => undefined);
    return () => { live = false; };
  }, [isLoggedIn]);
  const _notificationCount = unread;
  const accountLabel = !ready ? _accountLabel : isLoggedIn ? user.name.split(' ')[0] : 'Login';

  return (
    <Header $webOnly={webOnly} $sticky={sticky}>
      <HeaderInner>
        <Brand
          type="button"
          aria-label={`${_brand.name}${_brand.accent}`}
          onClick={() => navigate(AppRoutes.main)}
        >
          <BrandMark src={_brand.logo} alt="" />
          <BrandText>
            <BrandName>
              {_brand.name}
              <span>{_brand.accent}</span>
            </BrandName>
          </BrandText>
        </Brand>
        {search ? (
          <SearchInputShell>
            <i className={search.loading ? 'pi pi-spin pi-spinner' : 'pi pi-search'} aria-hidden />
            <input ref={search.inputRef} type="search" value={search.value} placeholder={_searchPlaceholder}
              aria-label="Search products" onChange={(event) => search.onChange(event.target.value)} />
          </SearchInputShell>
        ) : (
          <SearchPill type="button" onClick={() => navigate(searchHref)}>
            <span>{_searchPlaceholder}</span>
            <i className="pi pi-search" aria-hidden />
          </SearchPill>
        )}
        <HeaderActions>
          <AccountButton type="button" onClick={() => navigate(isLoggedIn || !ready ? AppRoutes.profile : AppRoutes.login)}>
            <i className="pi pi-user" aria-hidden />
            {accountLabel}
            <i className="pi pi-chevron-down" aria-hidden />
          </AccountButton>
          {isPartner && <CartButton
            type="button"
            title={_tooltips.rewards}
            aria-label={_tooltips.rewards}
            onClick={() => navigate(AppRoutes.myRewards)}
          >
            <i className="pi pi-star-fill" aria-hidden />
            {_rewardPoints < 0 && <CartBadge>{capBadge(_rewardPoints, 999)}</CartBadge>}
          </CartButton>}
          <CartButton
            type="button"
            title={_tooltips.cart}
            aria-label={count > 0 ? `${_tooltips.cart}, ${count} items` : _tooltips.cart}
            onClick={() => navigate(AppRoutes.cart)}
          >
            <i className="pi pi-shopping-cart" aria-hidden />
            {count > 0 && <CartBadge key={count}>{capBadge(count, 99)}</CartBadge>}
          </CartButton>
          <CartButton
            type="button"
            title={_tooltips.wishlist}
            aria-label={saved > 0 ? `${_tooltips.wishlist}, ${saved} saved` : _tooltips.wishlist}
            onClick={() => navigate('/wishlist')}
          >
            <i className={saved > 0 ? 'pi pi-heart-fill' : 'pi pi-heart'} aria-hidden />
            {saved > 0 && <NotificationBadge key={saved}>{capBadge(saved, 99)}</NotificationBadge>}
          </CartButton>
          <CartButton
            type="button"
            title={_tooltips.notifications}
            aria-label={
              _notificationCount > 0
                ? `${_tooltips.notifications}, ${_notificationCount} unread`
                : _tooltips.notifications
            }
            onClick={() => navigate(AppRoutes.notifications)}
          >
            <i className="pi pi-bell" aria-hidden />
            {_notificationCount > 0 && (
              <NotificationBadge>{capBadge(_notificationCount, 99)}</NotificationBadge>
            )}
          </CartButton>
        </HeaderActions>
      </HeaderInner>
    </Header>
  );
}

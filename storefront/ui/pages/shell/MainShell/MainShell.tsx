import { useEffect, useState } from 'react';
import { useLocation, useNavigate } from '@/ui/router';
import { AppRoutes } from '../../../routes/appRoutes';
import type { CategoryBrowseArgs } from '../../../routes/appRoutes';
import type { HomeCategory } from '../../../services/catalog/catalogModels';
import { useLiveLocation } from '../../../session/LocationContext';
import { useCatalog, categoryHref } from '../../../session/CatalogContext';
import { useSession } from '../../../session/SessionContext';
import { HomeDashboard } from '../../home/HomeDashboard';
import { StorefrontHeader } from '../../../shared/StorefrontHeader';
import { WebSideMenu } from '../../../shared/WebSideMenu';
import { StorefrontFooter } from '../../../shared/StorefrontFooter';
import {
  Shell,
  ShellBody,
  Main,
  TabHeader,
  TabTitle,
  TabBody,
  BottomNav,
  BottomNavItem,
  BottomNavIndicator,
  BottomNavLabel,
  Fab,
} from './MainShell.styles';

const tabs = [
  { tab: 'home', icon: 'pi-home', label: 'Home' },
  { tab: 'categories', icon: 'pi-th-large', label: 'Categories' },
  { tab: 'wishlist', icon: 'pi-heart', label: 'Wishlist' },
] as const;
const tabIndex = (tab?: string) =>
  Math.max(
    0,
    tabs.findIndex((t) => t.tab === tab),
  );
/** Phone bottom bar: Home + Wishlist only (each takes half the width). The Categories tab itself stays — the web side
 *  menu and links that open it keep working; categories are also on the Home screen ("Shop by Category"). */
const bottomTabs = tabs.filter((t) => t.tab !== 'categories');

/**
 * Flutter `MainShell` — root shell after authentication. Mobile keeps the
 * bottom `NavigationBar` + AI assistant FAB (Home tab only). Web (≥ md) moves
 * Home + Categories into a side menu under the app-wide `StorefrontHeader`
 * (Wishlist opens from the header's heart icon), with the catalog categories
 * listed under them and the FAB as a card at the bottom.
 */
export function MainShell() {
  const navigate = useNavigate();
  const location = useLocation();
  const { isLoggedIn } = useSession();
  const { categories: allCategories } = useCatalog();
  const requestedTab = (location.state as { tab?: string } | null)?.tab;
  const [index, setIndex] = useState(() => tabIndex(requestedTab));
  const [lastLocationKey, setLastLocationKey] = useState(location.key);
  // Live location while the shell is open, once the customer has allowed it (from "Use current location" or the
  // ChooseLocation page). It never pops a permission prompt just for opening the home page; stops on leaving.
  useLiveLocation();
  void isLoggedIn;

  if (location.key !== lastLocationKey) {
    setLastLocationKey(location.key);
    if (requestedTab) setIndex(tabIndex(requestedTab));
  }

  const openCategory = (category: HomeCategory) => {
    const args: CategoryBrowseArgs = { categoryId: category.id, categoryName: category.name };
    navigate(categoryHref(category.id), { state: args });
  };
  const openAiAssistant = () => navigate(AppRoutes.aiAssistant);

  // The kit's AI assistant has no backend yet, so its button stays hidden.
  const showAi = false as boolean;
  const current = tabs[index];

  return (
    <Shell>
      <StorefrontHeader webOnly />

      <ShellBody>
        <WebSideMenu
          activeTab={current.tab}
          onSelectTab={(tab) => setIndex(tabIndex(tab.tab))}
          showAi={showAi}
        />

        <Main>
          {index === 0 ? (
            <HomeDashboard categories={allCategories} onCategoryTap={openCategory} />
          ) : (
            // Tabs 1–2 are not converted yet — Flutter `_TabScaffold` title only.
            <>
              <TabHeader>
                <TabTitle>{current.label}</TabTitle>
              </TabHeader>
              <TabBody>Coming Soon...</TabBody>
            </>
          )}
        </Main>
      </ShellBody>

      {showAi && (
        <Fab
          type="button"
          title="AI Assistant"
          aria-label="AI Assistant"
          onClick={openAiAssistant}
        >
          <i className="pi pi-sparkles" aria-hidden="true" />
        </Fab>
      )}

      <StorefrontFooter webOnly />

      <BottomNav aria-label="Main menu">
        {bottomTabs.map((tab) => (
          <BottomNavItem
            key={tab.tab}
            type="button"
            $active={tab.tab === current.tab}
            aria-current={tab.tab === current.tab ? 'page' : undefined}
            onClick={() => setIndex(tabIndex(tab.tab))}
          >
            <BottomNavIndicator $active={tab.tab === current.tab}>
              <i className={`pi ${tab.icon}`} aria-hidden="true" />
            </BottomNavIndicator>
            <BottomNavLabel>{tab.label}</BottomNavLabel>
          </BottomNavItem>
        ))}
      </BottomNav>
    </Shell>
  );
}

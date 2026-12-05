import { ChangeDetectionStrategy, Component, signal } from '@angular/core';
import { TerminalsList } from '../../terminal/terminals-list/terminals-list';
import { UsersPage } from '../users-page/users-page';

type AdminTab = 'users' | 'terminals';

const TABS: { id: AdminTab; label: string }[] = [
  { id: 'users', label: 'Users' },
  { id: 'terminals', label: 'Terminals' },
];

/**
 * `/admin` — admin-only shell with Users and Terminals tabs, mirroring the
 * repo view's tab bar. Gated by `adminGuard` on the route.
 */
@Component({
  selector: 'app-admin-page',
  changeDetection: ChangeDetectionStrategy.OnPush,
  imports: [UsersPage, TerminalsList],
  templateUrl: './admin-page.html',
  styleUrl: './admin-page.scss',
})
export class AdminPage {
  protected readonly tabs = TABS;
  protected readonly activeTab = signal<AdminTab>('users');

  protected selectTab(tab: AdminTab): void {
    this.activeTab.set(tab);
  }
}

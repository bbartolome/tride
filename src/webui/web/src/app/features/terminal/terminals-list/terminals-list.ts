import { DatePipe } from '@angular/common';
import { ChangeDetectionStrategy, Component, inject, signal } from '@angular/core';
import { RouterLink } from '@angular/router';
import { firstValueFrom } from 'rxjs';
import { ApiClient } from '../../../core/api.client';
import { ApiError } from '../../../core/error.interceptor';
import { TerminalSummary } from '../../../core/api.types';
import { EmptyState } from '../../../shared/empty-state/empty-state';

type LoadStatus = 'idle' | 'loading' | 'loaded' | 'error';

/**
 * Terminals tab of `/admin` — every open tmux session (shell or claude) as a
 * card, each with a close button. New terminals are opened from repo and
 * browse pages, not here.
 *
 * `TerminalSummary.cwd` is already workspace-relative (F128) — rendered
 * directly, with no attempt to "prettify" an absolute path that was never
 * there in the first place.
 *
 * Close uses a light `window.confirm()`, NOT the typed
 * `ConfirmDialogService` — that dialog is reserved for destructive git
 * operations (discard/force-push/force-delete-branch) where a stray tap
 * could lose history; closing a terminal is comparatively low-stakes and
 * tmux sessions are cheap to recreate.
 */
@Component({
  selector: 'app-terminals-list',
  changeDetection: ChangeDetectionStrategy.OnPush,
  imports: [DatePipe, RouterLink, EmptyState],
  templateUrl: './terminals-list.html',
  styleUrl: './terminals-list.scss',
})
export class TerminalsList {
  private readonly api = inject(ApiClient);

  protected readonly status = signal<LoadStatus>('idle');
  protected readonly terminals = signal<TerminalSummary[]>([]);
  protected readonly error = signal<ApiError | null>(null);

  /** Bound into `<app-empty-state [retry]>` — must stay a stable identity. */
  protected readonly reload = (): void => {
    void this.load();
  };

  constructor() {
    void this.load();
  }

  protected async remove(terminal: TerminalSummary, event: Event): Promise<void> {
    // The card itself is a routerLink `<a>` — stop this button's click
    // from also triggering navigation into the terminal we're closing.
    event.preventDefault();
    event.stopPropagation();
    if (
      !window.confirm(`Close terminal "${terminal.label}"? This ends the session.`)
    ) {
      return;
    }
    try {
      await firstValueFrom(this.api.removeTerminal(terminal.id));
      await this.load();
    } catch (err) {
      this.error.set(err as ApiError);
    }
  }

  protected displayCwd(cwd: string): string {
    return cwd.length > 0 ? cwd : '(workspace root)';
  }

  private async load(): Promise<void> {
    this.status.set('loading');
    try {
      const terminals = await firstValueFrom(this.api.listTerminals());
      this.terminals.set(terminals);
      this.status.set('loaded');
    } catch (err) {
      this.error.set(err as ApiError);
      this.status.set('error');
    }
  }
}

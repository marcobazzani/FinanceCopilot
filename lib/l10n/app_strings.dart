import '../database/edit_log.dart';
import '../database/tables.dart';
import '../services/classification/ledger_roles.dart';
import '../services/classification/rule_transfer_service.dart' show RuleFileProblem;
import '../services/classification/untracked_explanation.dart' show UntrackedPart;

/// Simple two-language (EN / IT) string table.
/// Access via [appStringsProvider] in Riverpod widgets.
class AppStrings {
  final bool _it;
  const AppStrings._({required bool italian}) : _it = italian;

  static const en = AppStrings._(italian: false);
  static const it = AppStrings._(italian: true);

  factory AppStrings.of(String langCode) {
    return langCode.startsWith('it') ? AppStrings.it : AppStrings.en;
  }

  // ── Common ──────────────────────────────────────────────
  String get cancel => _it ? 'Annulla' : 'Cancel';
  String get save => _it ? 'Salva' : 'Save';
  String get add => _it ? 'Aggiungi' : 'Add';
  String get edit => _it ? 'Modifica' : 'Edit';
  String get delete => _it ? 'Elimina' : 'Delete';
  String get create => _it ? 'Crea' : 'Create';
  String get update => _it ? 'Aggiorna' : 'Update';
  String get back => _it ? 'Indietro' : 'Back';
  String get search => _it ? 'Cerca' : 'Search';
  String get name => _it ? 'Nome' : 'Name';
  String get amount => _it ? 'Importo' : 'Amount';
  String get description => _it ? 'Descrizione' : 'Description';
  String get currency => _it ? 'Valuta' : 'Currency';
  String get date => _it ? 'Data' : 'Date';
  String get notes => _it ? 'Note' : 'Notes';
  String get active => _it ? 'Attivo' : 'Active';
  String get inactive => _it ? 'Inattivo' : 'Inactive';
  String get optional => _it ? 'Opzionale' : 'Optional';
  String get none => _it ? 'Nessuno' : 'None';
  String get wipe => _it ? 'Cancella tutto' : 'Wipe';
  String get next => _it ? 'Avanti' : 'Next';
  String get required => _it ? 'Obbligatorio' : 'Required';
  String get notMapped => _it ? 'Non mappato' : 'Not mapped';
  String get cannotBeUndone => _it ? 'Questa operazione non può essere annullata.' : 'This cannot be undone.';
  String error(Object e) => _it ? 'Errore: $e' : 'Error: $e';
  String get invalid => _it ? 'Non valido' : 'Invalid';
  String get invalidNumber => _it ? 'Numero non valido' : 'Invalid number';
  String get overview => _it ? 'Panoramica' : 'Overview';

  // ── App shell / navigation ──────────────────────────────
  String get navDashboard => 'Dashboard';
  String get navAccounts => _it ? 'Conti' : 'Accounts';
  String get allAccounts => _it ? 'Tutti i conti' : 'All accounts';
  String get navAssets => _it ? 'Portafoglio' : 'Assets';
  String get navPillars => _it ? 'Pilastri' : 'Pillars';

  // ── Pillars ────────────────────────────────────────────
  String get pillarsTitle => _it ? 'Pilastri' : 'Pillars';
  String get pillarsEmptyTitle => _it ? 'Nessun pilastro' : 'No pillars yet';
  String get pillarsEmptyCta => _it ? 'Crea il tuo primo pilastro' : 'Create your first pillar';
  String get pillarCreateTitle => _it ? 'Nuovo pilastro' : 'New pillar';
  String get pillarEditTitle => _it ? 'Modifica pilastro' : 'Edit pillar';
  String get pillarFieldName => _it ? 'Nome' : 'Name';
  String get pillarFieldTargetValue => _it ? 'Valore obiettivo' : 'Target value';
  String get pillarFieldTargetCurrency => _it ? 'Valuta obiettivo' : 'Target currency';
  String get pillarUnassigned => _it ? 'Non assegnato' : 'Unassigned';
  String get pillarObjective => _it ? 'Obiettivo' : 'Objective';
  String get pillarHistoryTitle => _it ? 'Storico' : 'History';
  String get pillarAssignToTitle => _it ? 'Assegna a un pilastro' : 'Assign to pillar';
  String get pillarDeleteConfirm =>
      _it ? 'Eliminare questo pilastro? Le assegnazioni verranno rimosse.' : 'Delete this pillar? Assignments will be removed.';
  String pillarValue(String formatted) => _it ? 'Valore: $formatted' : 'Value: $formatted';
  String pillarTarget(String formatted) => _it ? 'Obiettivo: $formatted' : 'Target: $formatted';
  String get pillarAbsoluteReturn => _it ? 'Rendimento assoluto' : 'Absolute return';
  String get pillarTwrr => 'TWRR';
  String get pillarCagr => 'CAGR';
  String get pillarAbsoluteReturnShort => _it ? 'Ass.' : 'Abs';
  String get pillarTwrrShort => 'TWRR';
  String get pillarCagrShort => 'CAGR';
  String pillarAssetCount(int n) => _it ? '$n asset' : (n == 1 ? '1 asset' : '$n assets');
  String get pillarShowAllAssets => _it ? 'Tutti gli asset' : 'All assets';
  String get pillarShowInPillarOnly => _it ? 'Solo nel pilastro' : 'In pillar only';
  String get pillarSearchAssets => _it ? 'Cerca asset…' : 'Search assets…';
  String pillarUnitsOf(String n, String total) => _it ? '$n di $total unità' : '$n of $total units';
  String pillarMaxPercent(int p) => _it ? 'max $p%' : 'max $p%';

  /// Why the cap is below 100%: standard pillars partition a holding, so units
  /// already assigned to another standard pillar are unavailable here. Without
  /// naming the reason, a "max 97%" slider looks broken.
  String pillarMaxPercentElsewhere(int p, String qty) =>
      _it ? 'max $p% · $qty unità in altri pilastri' : 'max $p% · $qty units in other pillars';
  String get pillarPickPillar => _it ? 'Scegli pilastro' : 'Pick pillar';
  String get pillarTabPillars => _it ? 'Pilastri' : 'Pillars';
  String get pillarTabPortfolioModels => _it ? 'Modelli' : 'Portfolio Models';
  String get pillarTabVirtualPortfolios => _it ? 'Portafogli virtuali' : 'Virtual Portfolios';

  // ── Virtual Portfolios ─────────────────────────────────
  String get virtualPortfolioCreateTitle => _it ? 'Nuovo portafoglio virtuale' : 'New virtual portfolio';
  String get virtualPortfolioEditTitle => _it ? 'Modifica portafoglio virtuale' : 'Edit virtual portfolio';
  String get virtualPortfoliosEmptyTitle => _it ? 'Nessun portafoglio virtuale' : 'No virtual portfolios yet';
  String get virtualPortfoliosEmptyCta => _it ? 'Crea il tuo primo portafoglio virtuale' : 'Create your first virtual portfolio';
  String get virtualPortfolioDeleteConfirm => _it
      ? 'Eliminare questo portafoglio virtuale? Le assegnazioni verranno rimosse.'
      : 'Delete this virtual portfolio? Assignments will be removed.';
  String get pillarValueAndPerformance => _it ? 'Valore e rendimento' : 'Value & Performance';
  String get portfolioModelsBuiltIn => _it ? 'Predefiniti' : 'Built-in';
  String get portfolioModelsCustom => _it ? 'Personalizzati' : 'Custom';
  String get portfolioModelsEmpty => _it ? 'Nessun modello' : 'No models yet';
  String get portfolioModelCreateTitle => _it ? 'Nuovo modello' : 'New portfolio model';
  String get portfolioModelEditTitle => _it ? 'Modifica modello' : 'Edit portfolio model';
  String get portfolioModelField => _it ? 'Modello portafoglio' : 'Portfolio model';
  String get portfolioModelNone => _it ? 'Nessun modello' : 'No model';
  String get portfolioModelFull => _it ? 'Completo' : 'Full';
  String get portfolioModelMini => _it ? 'Mini' : 'Mini';
  String get portfolioModelCustom => _it ? 'Personalizzato' : 'Custom';
  String portfolioModelYear(int year) => _it ? 'Anno $year' : 'Year $year';
  String portfolioModelEquity(int pct) => _it ? '$pct% azionario' : '$pct% equity';
  String get portfolioModelIsin => 'ISIN';
  String get portfolioModelWeight => _it ? 'Peso (%)' : 'Weight (%)';
  String get portfolioModelDescription => _it ? 'Descrizione' : 'Description';
  String get portfolioModelAddRow => _it ? 'Aggiungi riga' : 'Add row';
  String get portfolioModelSearchResolveFailed =>
      _it ? 'Impossibile ricavare un ISIN valido dallo strumento selezionato.' : 'Could not resolve a valid ISIN for the selected instrument.';
  String get portfolioModelDeleteConfirm => _it
      ? 'Eliminare questo modello personalizzato? Le associazioni ai pilastri verranno rimosse.'
      : 'Delete this custom model? Pillar associations will be removed.';
  String portfolioModelWeightTotal(String value) => _it ? 'Totale: $value%' : 'Total: $value%';
  String get portfolioModelReadOnly => _it ? 'Modello predefinito non modificabile' : 'Built-in model is read-only';
  String get portfolioDivergenceTitle => _it ? 'Divergenza dal modello' : 'Model divergence';
  String get portfolioDivergenceTarget => _it ? 'Obiettivo' : 'Target';
  String get portfolioDivergenceCurrent => _it ? 'Attuale' : 'Current';
  String get portfolioDivergenceDelta => _it ? 'Scostamento' : 'Divergence';
  String get portfolioUnmatchedRows => _it ? 'Righe modello non abbinate' : 'Unmatched model rows';
  String get portfolioExtraHoldings => _it ? 'Posizioni extra' : 'Extra holdings';
  String get portfolioUnresolvedRows => _it ? 'Non risolti' : 'Unresolved';
  String get rebalance => _it ? 'Ribilancia' : 'Rebalance';
  String get rebalanceTitle => _it ? 'Anteprima ribilanciamento' : 'Rebalance preview';
  String get rebalanceSellAndBuy => _it ? 'Vendi e compra' : 'Sell and buy';
  String get rebalanceBuyOnly => _it ? 'Solo acquisti' : 'Buy only';
  String get rebalanceScopeAll => _it ? 'Tutti i pilastri' : 'All Pillars';
  String get rebalanceContribution => _it ? 'Contributo' : 'Contribution';
  String get rebalanceEstimatedTax => _it ? 'Tasse stimate' : 'Estimated tax';
  String get rebalanceCashAfterSales => _it ? 'Liquidità dopo le vendite' : 'Cash after sells';
  String get rebalanceAvailableCash => _it ? 'Liquidità disponibile' : 'Available cash';
  String get rebalanceExecutedBuy => _it ? 'Acquisti eseguiti' : 'Executed buys';
  String get rebalanceCashRemaining => _it ? 'Contante residuo' : 'Cash remaining';
  String get rebalanceWholeUnitsOnly => _it ? 'Solo unità intere' : 'Whole units only';
  String get rebalanceUpdatingMarketData => _it ? 'Aggiornamento dati di mercato...' : 'Updating market data...';
  String get rebalanceQuantity => _it ? 'Quantità' : 'Quantity';
  String get rebalanceTargetPlaceholder => _it ? 'Asset target da creare' : 'Target asset placeholder';
  String get rebalanceNotExecutable => _it ? "Non applicabile finché l'asset non esiste" : 'Not executable until the asset exists';
  String get rebalanceDraftRows => _it ? 'Transazioni proposte' : 'Draft transactions';
  String get rebalanceNoTrades => _it ? 'Nessuna transazione proposta' : 'No draft transactions';
  String get rebalanceApplyDraft => _it ? 'Applica bozza' : 'Apply draft';
  String get rebalanceApplyConfirmTitle => _it ? 'Applicare la bozza?' : 'Apply draft?';
  String get rebalanceApplyConfirmBody =>
      _it ? 'Verranno creati eventi asset per le righe proposte.' : 'Asset events will be created for the draft rows.';
  String get rebalanceBuy => _it ? 'Acquisto' : 'Buy';
  String get rebalanceSell => _it ? 'Vendita' : 'Sell';
  String get rebalanceMissingModel => _it ? 'Modello mancante' : 'Missing model';
  String get rebalanceMissingQuantity => _it ? 'Quantità mancante' : 'Missing current quantity';
  String get rebalanceMissingPrice => _it ? 'Prezzo mancante' : 'Missing market price';
  String get rebalanceMissingFx => _it ? 'Cambio mancante' : 'Missing FX rate';
  String get rebalanceMissingCostFx => _it ? 'Cambio storico mancante' : 'Missing cost-basis FX';
  String get rebalanceMissingIsin => _it ? 'ISIN mancante' : 'Missing ISIN';
  String get rebalanceUnmatchedModelItem => _it ? 'ISIN non presente nel pilastro' : 'ISIN not held in pillar';
  String get navAdjustments => _it ? 'Aggiustamenti' : 'Adjustments';
  String get navIncome => _it ? 'Entrate' : 'Income';
  String get tooltipHideAmounts => _it ? 'Nascondi importi' : 'Hide amounts';
  String get tooltipShowAmounts => _it ? 'Mostra importi' : 'Show amounts';
  String get tooltipWaybackMachine => _it ? 'Wayback Machine' : 'Wayback Machine';
  String waybackActiveTooltip(String date) => _it ? 'Wayback Machine: $date' : 'Wayback Machine: $date';
  String get waybackCurrentDate => _it ? 'Data corrente' : 'Current date';
  String get waybackReset => _it ? 'Usa oggi' : 'Use today';
  String get waybackLastEndOfMonth => _it ? 'Fine mese scorso' : 'Last end of month';
  String get waybackLastEndOfYear => _it ? 'Fine anno scorso' : 'Last end of year';
  String get waybackNextEndOfMonth => _it ? 'Fine mese corrente' : 'Next end of month';
  String get waybackNextEndOfYear => _it ? 'Fine anno corrente' : 'Next end of year';
  String get waybackCustom => _it ? 'Personalizzata...' : 'Custom...';
  String get tooltipRefresh => _it ? 'Aggiorna' : 'Refresh';
  String get tooltipSettings => _it ? 'Impostazioni' : 'Settings';
  String get tooltipImportFile => _it ? 'Importa file' : 'Import File';

  // ── Settings ────────────────────────────────────────────
  String get settingsTitle => _it ? 'Impostazioni' : 'Settings';
  String get settingsCurrency => _it ? 'Valuta predefinita' : 'Default Currency';
  String get settingsDefaultTaxRate => _it ? 'Aliquota fiscale predefinita (%)' : 'Default Tax Rate (%)';
  String get settingsDefaultTaxRateHelp => _it
      ? 'Usata per le plusvalenze quando l\'asset non ha un\'aliquota propria.'
      : 'Used for capital gains when the asset has no per-asset rate.';
  String get settingsTaxRateInvalid => _it ? 'Inserisci un numero tra 0 e 100' : 'Enter a value between 0 and 100';
  String get settingsChartEditor => _it ? 'Editor dei grafici (debug)' : 'Chart editor (debug)';
  String settingsChartEditorHelp(bool defaultOn) => _it
      ? 'Modifica, riordina ed esporta i grafici dello Storico. Predefinito: ${defaultOn ? 'attivo' : 'disattivo'}.'
      : 'Edit, reorder and export the History charts. Default: ${defaultOn ? 'on' : 'off'}.';
  String get settingsResetToDefault => _it ? 'Ripristina predefinito' : 'Reset to default';
  String get settingsNumberFormat => _it ? 'Formato numeri/date' : 'Number/Date Format';
  String get settingsLanguage => _it ? 'Lingua interfaccia' : 'Interface Language';
  String get settingsClearCache => _it ? 'Cancella dati in cache' : 'Clear cached data';
  String get settingsClearCacheSubtitle => _it ? 'Prezzi, tassi di cambio, composizione' : 'Prices, exchange rates, composition';
  String get settingsClearButton => _it ? 'Cancella' : 'Clear';
  String get settingsCacheCleared => _it ? 'Dati in cache cancellati' : 'Cached data cleared';
  String get settingsExportDb => _it ? 'Esporta DB' : 'Export DB';
  String get settingsImportDb => _it ? 'Importa DB' : 'Import DB';
  String get settingsExportSuccess => _it ? 'Database esportato' : 'Database exported';
  String get settingsImportSuccess => _it ? 'Database importato' : 'Database imported';
  String get settingsImportWarningTitle => _it ? 'Sostituire il database?' : 'Replace database?';
  String get settingsImportWarningBody =>
      _it ? 'Tutti i dati attuali verranno sostituiti. Vuoi esportare prima?' : 'All current data will be replaced. Export first?';
  String get settingsExportFirst => _it ? 'Esporta prima' : 'Export First';
  String get settingsReplaceAnyway => _it ? 'Sostituisci' : 'Replace';

  // ── Import/Export DB ──────────────────────────────────────
  String get tooltipImportExportDb => _it ? 'Importa/Esporta Database' : 'Import/Export Database';
  String get importExportTitle => _it ? 'Importa / Esporta Database' : 'Import / Export Database';
  String get importExportExportHint => _it ? 'Salva una copia del database' : 'Save a copy of your database';
  String get importExportImportHint => _it ? 'Sostituisci con un file esterno' : 'Replace with an external file';
  String get importExportBackupDrive => _it ? 'Backup su Google Drive' : 'Backup to Google Drive';
  String get importExportBackupDriveHint => _it
      ? 'Carica il database corrente su Drive (sovrascrive il backup precedente)'
      : 'Upload current database to Drive (overwrites previous backup)';
  String get importExportRestoreDrive => _it ? 'Ripristina da Google Drive' : 'Restore from Google Drive';
  String get importExportRestoreDriveHint =>
      _it ? 'Sostituisci il database locale con il backup di Drive' : 'Replace local database with the Drive backup';
  String get importExportSignInFirst =>
      _it ? 'Accedi a Google Drive nelle Impostazioni per usare backup/restore' : 'Sign in to Google Drive in Settings to use backup/restore';
  String get importExportBackupConfirmTitle => _it ? 'Backup su Google Drive?' : 'Backup to Google Drive?';
  String importExportBackupConfirmBody(String? remoteInfo) {
    final base = _it ? 'Il backup attuale su Drive verrà sostituito.' : 'The current Drive backup will be overwritten.';
    if (remoteInfo == null) return base + (_it ? '\nNessun backup esistente.' : '\nNo existing backup.');
    return '$base\n${_it ? 'Backup esistente' : 'Existing backup'}: $remoteInfo';
  }

  String get importExportBackupSuccess => _it ? 'Backup completato' : 'Backup complete';
  String get importExportBackupFailed => _it ? 'Backup fallito' : 'Backup failed';
  String get importExportRestoreConfirmTitle => _it ? 'Ripristinare da Google Drive?' : 'Restore from Google Drive?';
  String importExportRestoreConfirmBody(String? remoteInfo) {
    final base = _it
        ? 'Il database locale verrà sostituito con il backup di Drive.'
        : 'Your local database will be replaced by the Drive backup.';
    if (remoteInfo == null) return base + (_it ? '\nNessun backup trovato su Drive.' : '\nNo backup found on Drive.');
    return '$base\n${_it ? 'Backup' : 'Backup'}: $remoteInfo';
  }

  String get importExportRestoreSuccess => _it ? 'Database ripristinato da Drive' : 'Database restored from Drive';
  String get importExportRestoreFailed => _it ? 'Ripristino fallito' : 'Restore failed';
  String get importExportRestoreEmpty => _it ? 'Nessun backup trovato su Drive' : 'No backup found on Drive';
  String importExportRemoteInfo(String size, String date, String? device) {
    final dev = device != null ? ', $device' : '';
    return '$size, $date$dev';
  }

  // ── Backup sync indicator ─────────────────────────────────
  String get syncBackupNewer =>
      _it ? 'Backup più recente su Google Drive: clicca per ripristinarlo' : 'Newer backup on Google Drive: click to restore it';
  String get syncBackupOlder => _it
      ? 'Modifiche non ancora salvate su Google Drive: clicca per fare il backup'
      : 'Changes not backed up to Google Drive yet: click to back up';
  String get syncMoreOptions => _it ? 'Altre opzioni…' : 'More options…';
  String get syncBackupOverwritesRemoteEdits => _it
      ? 'Il backup su Drive contiene modifiche fatte su un altro dispositivo che qui mancano: il backup le sovrascrive.'
      : 'The Drive backup has changes made on another device that this one lacks: backing up overwrites them.';
  String get syncRestoreDiscardsLocalEdits => _it
      ? 'Questo dispositivo ha modifiche che il backup non contiene: il ripristino le elimina.'
      : 'This device has changes the backup lacks: restoring discards them.';
  String syncBackupOlderCount(int n) => _it
      ? (n == 1
            ? '1 modifica non ancora salvata su Google Drive: clicca per fare il backup'
            : '$n modifiche non ancora salvate su Google Drive: clicca per fare il backup')
      : (n == 1
            ? '1 change not backed up to Google Drive yet: click to back up'
            : '$n changes not backed up to Google Drive yet: click to back up');
  String get syncNotBackedUpYet => _it ? 'Non ancora nel backup:' : 'Not backed up yet:';
  String get syncOnlyOnDrive => _it ? 'Solo su Drive:' : 'Only on Drive:';
  String get syncNewInBackup => _it ? 'Novità nel backup:' : 'New in the backup:';
  String get syncOnlyOnThisDevice => _it ? 'Solo su questo dispositivo:' : 'Only on this device:';

  String editKindLabel(EditKind kind) => switch (kind) {
    EditKind.added => _it ? 'Aggiunte' : 'Added',
    EditKind.changed => _it ? 'Modifiche' : 'Changed',
    EditKind.deleted => _it ? 'Eliminazioni' : 'Deleted',
  };

  String editAreaName(EditArea area) => switch (area) {
    EditArea.accounts => _it ? 'conti' : 'accounts',
    EditArea.transactions => _it ? 'movimenti dei conti' : 'account transactions',
    EditArea.intermediaries => _it ? 'intermediari' : 'intermediaries',
    EditArea.assets => _it ? 'asset' : 'assets',
    EditArea.assetEvents => _it ? 'operazioni sugli asset' : 'asset operations',
    EditArea.compositions => _it ? 'composizioni' : 'compositions',
    EditArea.incomes => _it ? 'entrate' : 'income',
    EditArea.categories => _it ? 'categorie' : 'categories',
    EditArea.rules => _it ? 'regole' : 'rules',
    EditArea.adjustments => _it ? 'aggiustamenti' : 'adjustments',
    EditArea.pillars => _it ? 'pilastri e portafogli virtuali' : 'pillars and virtual portfolios',
    EditArea.portfolioModels => _it ? 'modelli di portafoglio' : 'portfolio models',
    EditArea.importSettings => _it ? 'impostazioni di importazione' : 'import settings',
    EditArea.settings => _it ? 'impostazioni' : 'settings',
    EditArea.other => _it ? 'altri dati' : 'other data',
  };

  /// [header], then one line per kind of change naming the areas it touched,
  /// e.g. "• Added: accounts, assets".
  String syncChangeList(String header, Set<EditChange> changes) => [
    header,
    for (final kind in EditKind.values)
      if (changes.any((c) => c.$2 == kind))
        '• ${editKindLabel(kind)}: ${[
          for (final area in EditArea.values)
            if (changes.contains((area, kind))) editAreaName(area),
        ].join(', ')}',
  ].join('\n');

  // ── Landing page ──────────────────────────────────────────
  String get landingTitle => _it ? 'Benvenuto in FinanceCopilot' : 'Welcome to FinanceCopilot';
  String get landingSubtitle => _it ? 'Il tuo database è vuoto. Come vuoi iniziare?' : 'Your database is empty. How would you like to start?';
  String get landingImportDb => _it ? 'Importa Database Esistente' : 'Import Existing Database';
  String get landingStartFresh => _it ? 'Inizia da zero' : 'Start Fresh';
  String get landingSyncDrive => _it ? 'Sincronizza con Google Drive' : 'Sync with Google Drive';
  String get landingSyncProgress => _it ? 'Sincronizzazione in corso...' : 'Syncing your data...';

  // ── Wipe DB ──────────────────────────────────────────
  String get settingsWipeDb => _it ? 'Cancella database' : 'Wipe Database';
  String get settingsWipeDbSubtitle =>
      _it ? 'Esporta e cancella tutti i dati. Irreversibile.' : 'Export and delete all data. This cannot be undone.';
  String get settingsWipeButton => _it ? 'Esporta e cancella' : 'Export & Wipe';
  String get settingsWipeCancelled => _it ? 'Esporta prima annullato -- database non cancellato' : 'Export cancelled -- database not wiped';
  String get settingsWipeConfirmTitle => _it ? 'Sei sicuro?' : 'Are you sure?';
  String get settingsWipeConfirmBody => _it
      ? 'Il database è stato esportato. Tutti i dati verranno eliminati definitivamente.'
      : 'Your database has been exported. All data will be permanently deleted.';
  String get settingsWipeConfirm => _it ? 'Cancella definitivamente' : 'Delete Permanently';

  // ── Google Drive Sync ──────────────────────────────────
  String get settingsGoogleDrive => _it ? 'Google Drive Sync' : 'Google Drive Sync';
  String get settingsSyncSignIn => _it ? 'Accedi con Google' : 'Sign in with Google';
  String get settingsSyncSignOut => _it ? 'Esci' : 'Sign out';
  String settingsSyncSignedIn(String email) => _it ? 'Sincronizzato con $email' : 'Synced with $email';
  String get syncReauthNeeded =>
      _it ? 'Accedi di nuovo a Google Drive per continuare la sincronizzazione' : 'Please sign in to Google Drive again to continue syncing';

  // ── Dashboard ───────────────────────────────────────────
  String get dashTabHistory => _it ? 'Storico' : 'History';
  String get dashTabCashFlow => _it ? 'Flussi di cassa' : 'Cash Flow';
  String get dashTabAssetsOverview => _it ? 'Panoramica Asset' : 'Assets Overview';
  String get dashTabHealth => _it ? 'Salute' : 'Health';

  // ── Financial Health ──
  String get healthInvestmentCosts => _it ? 'Costi degli investimenti' : 'Investment Costs';
  String get healthAsset => _it ? 'Strumento' : 'Asset';
  String get healthTer => 'TER';
  String get healthMarketValue => _it ? 'Valore' : 'Value';
  String get healthAnnualCost => _it ? 'Costo annuo' : 'Annual Cost';
  String get healthNoTer => _it ? 'Nessun TER disponibile' : 'No TER data available';
  String get healthWeightedTer => _it ? 'TER medio ponderato' : 'Weighted Avg TER';

  // ── Health KPIs ──
  String get healthSummary => _it ? 'Riepilogo' : 'Summary';
  String get healthKpis => _it ? 'Indicatori ed Indici' : 'KPIs & Indices';
  String get healthPerformance => _it ? 'Performance e Diversificazione' : 'Performance & Diversification';
  String get healthDetails => _it ? 'Dettagli' : 'Details';

  // Ratings
  String get ratingOttimo => _it ? 'Ottimo' : 'Excellent';
  String get ratingBuono => _it ? 'Buono' : 'Good';
  String get ratingSufficiente => _it ? 'Sufficiente' : 'Fair';
  String get ratingScarso => _it ? 'Scarso' : 'Poor';
  String get ratingNa => _it ? 'N/D' : 'N/A';

  // Category headers
  String get healthCatLiquidity => _it ? 'Liquidità' : 'Liquidity';
  String get healthCatWealth => _it ? 'Finanziari e Ricchezza' : 'Financial & Wealth';
  String get healthCatDebt => _it ? 'Debiti' : 'Debt';

  // KPI names
  String get kpiLiquidityRatio => _it ? 'Indice di liquidità patrimoniale' : 'Net Worth Liquidity Ratio';
  String get kpiExpenseCoverage => _it ? 'Indice di copertura delle spese' : 'Expense Coverage';
  String get kpiSavingsRate => _it ? 'Tasso di risparmio' : 'Savings Rate';
  String get kpiInvestmentWeight => _it ? 'Peso del capitale investito' : 'Investment Weight';
  String get kpiLiquidAssetRatio => _it ? 'Indice di liquidabilità patrimoniale' : 'Liquid Asset Ratio';
  String get kpiIncomeToWealth => _it ? 'Tasso di sproporzione entrate/patrimonio' : 'Income-to-Wealth Ratio';
  String get kpiFireNumber => _it ? 'Numero FIRE' : 'FIRE number';
  String get kpiDebtToAssets => _it ? 'Debiti su patrimonio lordo' : 'Debt-to-Assets';
  String get kpiCreditLineUsage => _it ? 'Utilizzo dei fidi' : 'Credit-Line Usage';
  String get kpiAnnualizedReturn => _it ? 'Rendimento annualizzato' : 'Annualized Return';
  String get kpiLargestPosition => _it ? 'Posizione maggiore' : 'Largest Position';

  // KPI descriptions by rating
  String kpiCoverageDesc(int months) => _it
      ? 'La tua liquidità copre le tue spese per ${months == 1 ? '1 mese' : '$months mesi'}.'
      : 'Your cash covers your expenses for ${months == 1 ? '1 month' : '$months months'}.';
  String get kpiCoverageNoCash => _it
      ? 'Non hai liquidità per coprire le spese: i conti scoperti superano i fondi monetari.'
      : 'You have no cash to cover your expenses: your overdrawn accounts outweigh your money-market funds.';
  String kpiFireInsufficientData() =>
      _it ? 'Servono spese annuali registrate per stimare il numero FIRE.' : 'Annual expenses are required to estimate the FIRE number.';
  String get fireDialogTitle => _it ? 'Numero FIRE' : 'FIRE number';
  String get fireDialogIntro => _it
      ? 'Il numero FIRE è il capitale investito che pagherebbe le tue spese annuali per sempre con lo SWR scelto: spese degli ultimi 12 mesi ÷ SWR. L\'indicatore mostra quanta parte ne copre già il tuo patrimonio investibile (Net Asset Value senza gli aggiustamenti in uscita, gli immobili e gli alternativi; i fondi pensione contano, i debiti sono sottratti). È un indicatore di progresso, non una simulazione di pensionamento.'
      : 'The FIRE number is the invested wealth that would pay your yearly expenses for good at the chosen SWR: the expenses of the last 12 months ÷ SWR. The card shows how much of it your investable net worth already covers (Net Asset Value without outflow adjustments, real estate and alternative assets; pension funds count, debts are subtracted). It is a progress metric, not a retirement simulation.';
  String get fireSwrLabel => _it ? 'Tasso di prelievo sicuro (SWR)' : 'Safe Withdrawal Rate (SWR)';
  String get fireSwrHint => _it ? 'es. 2,75 = prelievo del 2,75% l\'anno' : 'e.g. 2.75 = 2.75% per year';
  String get fireNumberLabel => _it ? 'Numero FIRE' : 'FIRE number';
  String get fireAssetsLabel => _it ? 'Patrimonio investibile' : 'Investable net worth';
  String get fireGapLabel => _it ? 'Ancora da raggiungere' : 'Still to go';
  String get fireProgressLabel => _it ? 'Copertura target' : 'Target coverage';
  String get fireResetDefault => _it ? 'Ripristina predefinito' : 'Reset default';
  String get fireSwrInvalid => _it ? 'Inserisci un numero positivo' : 'Enter a positive number';
  String get fireExpensesEstimateLabel => _it ? 'Spese degli ultimi 12 mesi' : 'Expenses of the last 12 months';
  String get dashNoData => _it
      ? 'Nessun dato. Importa transazioni o aggiungi attività per iniziare.'
      : 'No data yet. Import transactions or add assets to get started.';
  String get dashNotEnoughData => _it ? 'Dati insufficienti per il grafico' : 'Not enough data to plot';
  String get dashAssets => _it ? 'Attività' : 'Assets';
  String get dashPriceChanges => _it ? 'Variazioni prezzo' : 'Price Changes';
  String get dashNoPriceData => _it ? 'Nessun dato di prezzo disponibile' : 'No price data available';
  String dashDefaultPeriodSet(String period) => _it ? 'Periodo predefinito impostato su $period' : 'Default period set to $period';
  String get dashDefaultPeriodMarker => _it ? 'Periodo predefinito' : 'Default period';
  String get dashTotals => _it ? 'Totali' : 'Totals';
  String get dashCash => _it ? 'Liquidità' : 'Cash';
  String get dashSaving => _it ? 'Risparmi' : 'Saving';
  String get dashPortfolio => _it ? 'Portafoglio' : 'Portfolio';
  String get dashLiquidInvestments => _it ? 'Investimenti liquidi' : 'Liquid Investments';
  // ── Chart editor (configurable History-tab charts) ──
  String get chartNewTitle => _it ? 'Nuovo grafico' : 'New Chart';
  String get moveUp => _it ? 'Sposta su' : 'Move up';
  String get moveDown => _it ? 'Sposta giù' : 'Move down';
  String get chartNewCustom => _it ? 'Grafico personalizzato…' : 'Custom chart…';
  String chartRestoreRole(String name) => _it ? 'Ripristina $name' : 'Restore $name';
  String get chartEditTitle => _it ? 'Modifica grafico' : 'Edit Chart';
  String get chartTitleLabel => _it ? 'Titolo grafico' : 'Chart title';
  String get chartSectionAccounts => _it ? 'Conti' : 'Accounts';
  String get chartSectionAssets => _it ? 'Attività' : 'Assets';
  String get chartSectionOutflowAdj => _it ? 'Aggiustamenti in uscita' : 'Outflow Adjustments';
  String get chartSectionInflowAdj => _it ? 'Aggiustamenti in entrata' : 'Inflow Adjustments';
  String get chartSectionEphemeralAdj => _it ? 'Aggiustamenti effimeri' : 'Ephemeral Adjustments';
  String get chartAssetInvested => _it ? 'Investito' : 'Invested';
  String get chartAssetMarket => _it ? 'Mercato' : 'Market';
  String get chartAssetGain => _it ? 'Guadagno' : 'Gain';
  String get chartAssetNet => _it ? 'Netto' : 'Net';
  String get chartAssetNetTooltip => _it
      ? 'Valore netto dopo imposte: Investito + max(0, Guadagno) × (1 − aliquota). Le perdite non vengono tassate.'
      : 'After-tax net value: Invested + max(0, Gain) × (1 − tax rate). Losses are not taxed.';
  String get chartAdjValue => _it ? 'Valore' : 'Value';
  String get chartAdjEvents => _it ? 'Eventi' : 'Events';
  String get chartSelectAll => _it ? 'Seleziona tutto' : 'Select All';
  String get chartDeselectAll => _it ? 'Deseleziona tutto' : 'Deselect All';
  String get chartCombineNewTitle => _it ? 'Combina grafici' : 'Combine Charts';
  String get chartCombineEditTitle => _it ? 'Modifica combinazione' : 'Edit Combined Chart';
  String get chartCombineTitleLabel => _it ? 'Titolo combinazione' : 'Combined chart title';
  String get chartCombinePickHint => _it ? 'Seleziona 2+ grafici:' : 'Select charts to combine (2+):';
  String get chartCombineAutoAll => _it ? 'Includi automaticamente tutti i grafici' : 'Auto-include all charts';
  String get chartCombineAutoAllHint =>
      _it ? 'La combinazione si aggiorna quando aggiungi o rimuovi grafici.' : 'The overlay updates as you add or remove charts.';
  String get chartDeleteTitle => _it ? 'Elimina grafico?' : 'Delete Chart?';
  String chartDeleteConfirm(String t) => _it ? 'Eliminare "$t"?' : 'Delete "$t"?';
  String get chartResetDefaults => _it ? 'Ripristina predefiniti' : 'Reset to Defaults';
  String get chartResetConfirmTitle => _it ? 'Ripristinare i grafici predefiniti?' : 'Reset charts to defaults?';
  String get chartResetConfirmBody => _it
      ? 'Tutti i grafici attuali saranno cancellati e sostituiti dai predefiniti. La configurazione salvata, se c\'è, viene dimenticata.'
      : 'All current charts will be deleted and replaced with the defaults. The saved configuration, if any, is forgotten.';
  String get chartSaveTitle => _it ? 'Salva grafici' : 'Save charts';
  String get chartsSaved => _it ? 'Grafici salvati' : 'Charts saved';
  String get chartsSaveFailed => _it ? 'Impossibile salvare i grafici' : 'The charts could not be saved';
  String get chartExportTitle => _it ? 'Esporta configurazione' : 'Export config';
  String get chartExportInstructions => _it
      ? 'Copiato negli appunti. Per renderlo il nuovo predefinito per tutti gli utenti:\n1. Apri assets/default_charts.json nell\'editor.\n2. Sostituisci il contenuto con quello degli appunti.\n3. flutter pub get && flutter build …\n4. Esegui il commit della modifica.'
      : 'Copied to clipboard. To make this the new default for every user:\n1. Open assets/default_charts.json in your editor.\n2. Replace its contents with the clipboard.\n3. flutter pub get && flutter build …\n4. Commit the asset change.';
  String get chartExportPartialTitle => _it ? 'Esportazione non possibile' : 'Cannot export';
  String chartExportPartialBody(String reason) => _it
      ? 'Almeno un grafico ha una selezione parziale di una categoria, quindi non può essere espresso senza id specifici. Modifica i grafici in modo che ogni sezione sia tutta selezionata o tutta deselezionata.\n\n$reason'
      : 'At least one chart has a partial category selection so it cannot be expressed without specific ids. Edit the charts so every section is fully selected or fully cleared.\n\n$reason';
  String get cfVelocity => _it ? 'Velocità' : 'Velocity';
  String get colTotal => _it ? 'Totale' : 'Total';
  String get legendAccounts => _it ? 'Conti' : 'Accounts';
  String get legendSpreadAdj => _it ? 'Agg. dilaz.' : 'Spread Adj.';
  String get legendIncomeAdj => _it ? 'Agg. reddito' : 'Income Adj.';
  String get legendEphemeralInflow => _it ? 'Fidi' : 'Credit Lines';
  String get legendTotal => _it ? 'Totale' : 'Total';
  String get showComponents => _it ? 'Mostra componenti' : 'Show components';
  String get hideComponents => _it ? 'Nascondi componenti' : 'Hide components';
  String get resetZoom => _it ? 'Reimposta zoom' : 'Reset zoom';
  String get colAsset => _it ? 'Attività' : 'Asset';
  String get colPrice => _it ? 'Prezzo' : 'Price';

  // ── Dashboard cash-flow chart titles ────────────────────
  String get chartYearlyBarTitle => _it ? 'Entrate / Uscite / Risparmio per Anno' : 'Income / Expenses / Savings per Year';
  String get chartMonthlyAvgTitle => _it ? 'Medie Mensili per Anno' : 'Monthly Averages per Year';
  String get chartMonthlyIncomeTitle => _it ? 'Entrate per Mese (per Anno)' : 'Income by Month (per Year)';
  String get chartMonthlyExpensesTitle => _it ? 'Uscite per Mese (per Anno)' : 'Expenses by Month (per Year)';
  String get chartYearlySummaryTitle => _it ? 'Riepilogo Annuale' : 'Yearly Summary';
  String get chartMonthlyIncTableTitle => _it ? 'Entrate Mensili per Anno (tabella)' : 'Monthly Income by Year (table)';
  String get chartMonthlyExpTableTitle => _it ? 'Uscite Mensili per Anno (tabella)' : 'Monthly Expenses by Year (table)';
  String get chartYoYTitle => _it ? 'Variazione YoY Entrate' : 'YoY Income Changes';
  String get allSeriesHidden => _it ? 'Tutte le serie nascoste' : 'All series hidden';

  // ── Dashboard table column headers ───────────────────────
  String get colYear => _it ? 'Anno' : 'Year';
  String get colIncome => _it ? 'Entrate' : 'Income';
  String get colExpenses => _it ? 'Uscite' : 'Expenses';
  String get colSavings => _it ? 'Risparmi' : 'Savings';
  String get colRate => _it ? 'Tasso%' : 'Rate%';
  String get colAvgMonthInc => _it ? 'Media/Mese Ent.' : 'Avg/Mo Inc';
  String get colAvgMonthExp => _it ? 'Media/Mese Usc.' : 'Avg/Mo Exp';
  String get colDailyInc => _it ? 'Giorn. Ent.' : 'Daily Inc';
  String get colDailyExp => _it ? 'Giorn. Usc.' : 'Daily Exp';
  String get colMonth => _it ? 'Mese' : 'Month';
  String get yoyRowLabel => _it ? 'A/A' : 'YoY';
  String get eoyFormula => _it
      ? 'Formula: totale anno prec. × progresso anno corr. ÷ stesso periodo anno prec.'
      : 'Formula: prev year total × current year progress ÷ prev year same period';
  String get needMoreYears => _it ? 'Necessari almeno 2 anni di dati.' : 'Need at least 2 years of data.';

  // ── Dashboard chart legend/tooltip labels ────────────────
  String get legendIncome => _it ? 'Entrate' : 'Income';
  String get legendExpenses => _it ? 'Uscite' : 'Expenses';
  String get legendSavings => _it ? 'Risparmi' : 'Savings';
  String get legendAvgMonthlyIncome => _it ? 'Media Mensile Entrate' : 'Avg Monthly Income';
  String get legendAvgMonthlyExpenses => _it ? 'Media Mensile Uscite' : 'Avg Monthly Expenses';
  String get legendAvgMonthlySavings => _it ? 'Media Mensile Risparmi' : 'Avg Monthly Savings';

  // ── Accounts ────────────────────────────────────────────
  String get noAccountsYet => _it ? 'Nessun conto.\nImporta un file per iniziare.' : 'No accounts yet.\nImport a file to get started.';
  String get newAccountTitle => _it ? 'Nuovo conto' : 'New Account';
  String get accountNameHint => _it ? 'es. Fineco' : 'e.g. Fineco';
  String get noTransactionsYet => _it ? 'Nessuna transazione' : 'No transactions yet';
  String transactionCount(int n) => _it ? (n == 1 ? '1 transazione' : '$n transazioni') : (n == 1 ? '1 transaction' : '$n transactions');

  // ── Cash Flow: why a figure is what it is ──────────────────
  String get cfExplainTapHint => _it ? 'Tocca per vedere come è calcolato' : 'Tap to see how it is calculated';
  String cfExplainTitle(String period, String figure) => '$period · $figure';
  String get cfExplainFormulaIncome => _it
      ? 'Entrate = i redditi registrati nel periodo (rimborsi e contributi pensione esclusi)'
      : 'Income = the income records of the period (refunds and pension contributions excluded)';
  String get cfExplainFormulaSavings => _it
      ? 'Risparmi = quanto è cresciuto il totale Risparmio nel periodo − contributi pensione'
      : 'Savings = how much the Saving total grew over the period − pension contributions';
  String get cfExplainFormulaExpenses => _it ? 'Uscite = Entrate − Risparmi' : 'Expenses = Income − Savings';
  String get cfExplainSectionIncome => _it ? 'Redditi registrati' : 'Income records';
  String get cfExplainSectionTransactions => _it ? 'Movimenti sui conti' : 'Transactions on your accounts';
  String get cfExplainSectionOpening =>
      _it ? 'Saldo già presente quando il conto è entrato nel totale' : 'Balance already in the account when it entered the total';
  String get cfExplainSectionInvestments => _it ? 'Investimenti' : 'Investments';
  String get cfExplainSectionAdjustments => _it ? 'Rettifiche' : 'Adjustments';
  String get cfExplainSectionPension => _it ? 'Contributi pensione' : 'Pension contributions';
  String get cfExplainSectionUnexplained =>
      _it ? 'Non spiegato dai movimenti (tassi di cambio)' : 'Not explained by the transactions (exchange rates)';
  String get cfExplainNoIncomeRecords => _it ? 'Nessun reddito registrato in questo periodo.' : 'No income records in this period.';
  String get cfExplainNothing => _it ? 'Nulla da spiegare in questo periodo.' : 'Nothing to explain in this period.';
  String get cfExplainTotal => _it ? 'Totale' : 'Total';
  String cfExplainMismatch(String cell) => _it
      ? 'Le righe non tornano con la cella, che mostra $cell: segnalalo, è un errore del calcolo.'
      : 'The rows do not add up to the cell, which shows $cell: please report it, the calculation is wrong.';
  String get cfExplainRowTapHint => _it ? 'Tocca una riga per vedere da cosa è composta' : 'Tap a row to see what it is made of';
  String get cfExplainRecordsTitle => _it ? 'Registrazioni' : 'Records';
  String get cfExplainBalanceFrom => _it ? 'Inizio periodo' : 'Start of the period';
  String get cfExplainBalanceTo => _it ? 'Fine periodo' : 'End of the period';
  String get cfExplainChange => _it ? 'Variazione' : 'Change';
  String get cfExplainEventsInPeriod => _it ? 'Eventi nel periodo' : 'Events in the period';
  String get cfExplainNoEventsInPeriod =>
      _it ? 'Nessun evento nel periodo: il valore è cambiato con il prezzo.' : 'No events in the period: the value moved with the price.';
  String since(String d) => _it ? 'Dal $d' : 'Since $d';
  String lastRecord(String d) => _it ? 'Ultimo record $d' : 'Last record $d';
  String accountCount(int n) => _it ? (n == 1 ? '1 conto' : '$n conti') : (n == 1 ? '1 account' : '$n accounts');
  String accountsTotalExcluded(int n) => _it
      ? (n == 1 ? '1 conto senza saldo o tasso di cambio escluso dal totale' : '$n conti senza saldo o tasso di cambio esclusi dal totale')
      : (n == 1
            ? '1 account without a balance or an exchange rate left out of the total'
            : '$n accounts without a balance or an exchange rate left out of the total');
  String inactiveAccounts(int n) => _it ? 'Inattivi ($n)' : 'Inactive ($n)';
  String get accountFilterTitle => _it ? 'Conti' : 'Accounts';
  String openAccount(String name) => _it ? 'Apri $name' : 'Open $name';

  // ── Account Detail ───────────────────────────────────────
  String get tooltipRecalcBalance => _it ? 'Ricalcola saldo' : 'Recalculate Balance';
  String get tooltipAddTransaction => _it ? 'Aggiungi transazione' : 'Add Transaction';
  String get tooltipEditAccount => _it ? 'Modifica conto' : 'Edit Account';
  String get tooltipWipeTransactions => _it ? 'Cancella transazioni' : 'Wipe Transactions';
  String get tooltipDeleteAccount => _it ? 'Elimina conto' : 'Delete Account';
  String get searchTransactions => _it ? 'Cerca transazioni...' : 'Search transactions...';
  String get noTransactionsToWipe => _it ? 'Nessuna transazione da cancellare.' : 'No transactions to wipe.';
  String get wipeAllTransactionsTitle => _it ? 'Cancellare tutte le transazioni?' : 'Wipe All Transactions?';
  String wipedTransactions(int n) => _it
      ? (n == 1 ? 'Cancellata 1 transazione. Config. importazione preservata.' : 'Cancellate $n transazioni. Config. importazione preservata.')
      : (n == 1 ? 'Wiped 1 transaction. Import config preserved.' : 'Wiped $n transactions. Import config preserved.');
  String get deleteAccountTitle => _it ? 'Elimina conto?' : 'Delete Account?';
  String deleteAccountConfirm(String n) => _it ? 'Eliminare "$n" e tutte le transazioni?' : 'Delete "$n" and all transactions?';
  String get editAccountTitle => _it ? 'Modifica conto' : 'Edit Account';
  String get institution => _it ? 'Istituto' : 'Institution';
  String get noTransactionsToRecalc => _it ? 'Nessuna transazione da ricalcolare.' : 'No transactions to recalculate.';
  String get recalcBalanceTitle => _it ? 'Ricalcola saldo' : 'Recalculate Balance';
  String get recalcBalanceHelp =>
      _it ? 'Scegli come calcolare il saldo per ogni transazione.' : 'Choose how to compute balanceAfter for each transaction.';
  String get recalcColumn => _it ? 'Colonna' : 'Column';
  String get recalcCumulative => _it ? 'Somma cumulativa' : 'Cumulative sum';
  String get recalcFiltered => _it ? 'Somma filtrata' : 'Filtered sum';
  String get noTransactionsImport =>
      _it ? 'Nessuna transazione.\nImporta un file per aggiungere transazioni.' : 'No transactions yet.\nImport a file to add transactions.';
  String get noMatchingTransactions => _it ? 'Nessuna transazione corrispondente.' : 'No matching transactions.';
  String get noDescription => _it ? '(nessuna descrizione)' : '(no description)';
  String get transferLabel => _it ? 'Trasferimento' : 'Transfer';
  String transferFromTo(String from, String to) => _it ? 'da $from a $to' : '$from to $to';
  String get balance => _it ? 'Saldo' : 'Balance';
  String recordCount(int n) => _it ? '$n record' : (n == 1 ? '1 record' : '$n records');
  String get balanceFromColumnHelp => _it
      ? 'Il saldo viene dalla colonna CSV importata (impostato durante l\'importazione)'
      : 'Balance is read from the imported CSV column (set during import)';
  String get balanceCumulativeHelp =>
      _it ? 'Saldo = somma progressiva degli importi dal più vecchio al più nuovo' : 'Balance = running sum of amount from oldest to newest';
  String get filterColumnLabel => _it ? 'Colonna filtro:' : 'Filter column:';
  String get includeValues => _it ? 'Includi valori:' : 'Include values:';
  String get all => _it ? 'Tutti' : 'All';
  String get recalculate => _it ? 'Ricalcola' : 'Recalculate';
  String recalculatedBalances(int n) =>
      _it ? (n == 1 ? 'Ricalcolato 1 saldo.' : 'Ricalcolati $n saldi.') : (n == 1 ? 'Recalculated 1 balance.' : 'Recalculated $n balances.');
  String balanceAnchoredOpening(String opening, String closing) => _it
      ? 'Saldo iniziale $opening dedotto dal saldo finale della banca ($closing): la storia precedente alla prima riga non è nell\'app.'
      : 'Opening balance $opening implied by the bank closing balance ($closing): history before the first row is not in the app.';
  String get balanceNotAnchored => _it
      ? 'Nessun saldo banca su cui ancorare: il saldo progressivo parte da 0.'
      : 'No bank balance to anchor on: the running balance starts at 0.';
  String get balancesOnValueDateTimeline => _it
      ? 'I saldi vengono ricalcolati per data valuta, ancorati al saldo finale della banca.'
      : 'Balances are recomputed on the value-date timeline, anchored on the bank\'s closing balance.';
  String wipeTransactionsBody(String name) => _it
      ? 'Verranno eliminate tutte le transazioni da "$name" ma il conto e la configurazione importazione (mappature colonne, chiavi dedup, impostazioni saldo) verranno mantenuti.\n\n'
      : 'This will delete all transactions from "$name" but keep the account and its import configuration (column mappings, dedup keys, balance settings).\n\n';

  // ── Assets ──────────────────────────────────────────────
  String get noAssetsYet =>
      _it ? 'Nessuna attività.\nImporta eventi attività per iniziare.' : 'No assets yet.\nImport asset events to get started.';
  String get newAssetTitle => _it ? 'Nuova attività' : 'New Asset';
  String get searchAssetsHint => _it ? 'Nome, ISIN, ticker o ID fondo' : 'Name, ISIN, ticker, or fund ID';
  String get noResultsFound => _it ? 'Nessun risultato trovato' : 'No results found';
  String get typeAtLeast3Chars => _it ? 'Inserisci almeno 3 caratteri' : 'Type at least 3 characters';
  String get enterManually => _it ? 'Inserisci manualmente' : 'Enter manually';

  // ── Instrument-not-found recovery (URL paste) ─────────────────────────
  // The user-facing copy refers to the source generically as
  // "il fornitore di dati di mercato" / "the market data provider".
  String get instrumentNotFoundHeadline => _it ? 'Strumento non trovato' : 'Instrument not found';
  String instrumentNotFoundExplanation(String query) {
    final q = query.trim().isEmpty ? (_it ? 'lo strumento' : 'the instrument') : query.trim();
    return _it
        ? 'Cerca "$q" su un motore di ricerca, apri la pagina sul sito del fornitore di dati di mercato e copia l\'indirizzo della pagina. Incollalo qui sotto.'
        : 'Search for "$q" on a search engine, open the page on the market data provider\'s site and copy the page address. Paste it below.';
  }

  String get pasteInstrumentUrlLabel => _it ? 'Indirizzo della pagina' : 'Page address';
  String get pasteUrlShort => _it ? 'Incolla URL' : 'Paste URL';
  String get verifyButton => _it ? 'Verifica' : 'Verify';
  String get urlInvalidFormat =>
      _it ? 'Indirizzo non valido. Deve iniziare con http:// o https://.' : 'Invalid address. It must start with http:// or https://.';
  String get urlWrongHost => _it
      ? 'L\'indirizzo non proviene dal fornitore di dati di mercato supportato.'
      : 'The address is not from the supported market data provider.';
  String get urlUnsupportedCategory => _it
      ? 'Categoria di strumento non supportata. Prova con un\'azione, ETF, fondo o obbligazione.'
      : 'Unsupported instrument category. Try a stock, ETF, fund or bond.';
  String get urlFetchFailed => _it
      ? 'Impossibile raggiungere la pagina. Verifica la connessione e riprova.'
      : 'Could not reach the page. Check your connection and try again.';
  String get urlParseFailed => _it
      ? 'Pagina trovata ma impossibile leggere i dati dello strumento. Controlla che l\'indirizzo punti alla scheda dello strumento.'
      : 'Page found but instrument data could not be read. Make sure the address points to the instrument page.';

  String get createAssetTitle => _it ? 'Crea attività' : 'Create Asset';
  String symbolLabel(String s) => _it ? 'Simbolo: $s' : 'Symbol: $s';
  String typeLabel(String t) => _it ? 'Tipo: $t' : 'Type: $t';
  String get stockExchange => _it ? 'Borsa valori' : 'Stock Exchange';
  String get newAssetManualTitle => _it ? 'Nuova attività (manuale)' : 'New Asset (Manual)';
  String get isinLabel => _it ? 'Identificatore (ISIN, ID fondo, ecc.)' : 'Identifier (ISIN, fund ID, etc.)';
  String get noEventsYetShort => _it ? 'Nessun evento' : 'No events yet';
  String get noMarketData => _it ? 'Quotazione non disponibile' : 'No market data';
  String nEvents(int n) => _it ? (n == 1 ? '1 evento' : '$n eventi') : (n == 1 ? '1 event' : '$n events');
  String sinceDate(String d) => _it ? 'Dal $d' : 'Since $d';
  String lastDate(String d) => _it ? 'Ultimo $d' : 'Last $d';

  // ── Asset Detail ─────────────────────────────────────────
  String get tooltipEditAsset => _it ? 'Modifica attività' : 'Edit Asset';
  String get tooltipWipeEvents => _it ? 'Cancella eventi' : 'Wipe Events';
  String get tooltipDeleteAsset => _it ? 'Elimina attività' : 'Delete Asset';
  String get eventsLabel => _it ? 'Eventi' : 'Events';
  String get noEventsYet => _it ? 'Nessun evento.\nImporta o aggiungi eventi manualmente.' : 'No events yet.\nImport or add events manually.';
  String get noEventsToWipe => _it ? 'Nessun evento da cancellare.' : 'No events to wipe.';
  String get wipeAllEventsTitle => _it ? 'Cancellare tutti gli eventi?' : 'Wipe All Events?';
  String wipedEvents(int n) =>
      _it ? (n == 1 ? 'Cancellato 1 evento.' : 'Cancellati $n eventi.') : (n == 1 ? 'Wiped 1 event.' : 'Wiped $n events.');
  String get deleteAssetTitle => _it ? 'Elimina attività?' : 'Delete Asset?';
  String deleteAssetConfirm(String n) => _it
      ? 'Eliminare "$n" e tutti i suoi eventi?\nQuesta operazione non può essere annullata.'
      : 'Delete "$n" and all its events?\nThis cannot be undone.';
  String get composition => _it ? 'Composizione' : 'Composition';
  String get searchAssetTitle => _it ? 'Cerca attività' : 'Search Asset';
  String get editAssetTitle => _it ? 'Modifica attività' : 'Edit Asset';
  String get tickerLabel => 'Ticker';
  String get tickerHint => _it ? 'es. SWDA' : 'e.g. SWDA';
  String isinPrefix(String isin) => 'ISIN: $isin';
  String taxRateLabel(String rate) => _it ? 'Aliquota: $rate%' : 'Tax rate: $rate%';
  String get compositionAssetClass => _it ? 'Classe attività' : 'Asset Class';
  String get compositionGeographic => _it ? 'Geografica' : 'Geographic';
  String get compositionSector => _it ? 'Settore' : 'Sector';
  String get compositionTopHoldings => _it ? 'Posizioni principali' : 'Top Holdings';
  String get sourceLabelGeneric => _it ? 'Apri fonte' : 'Open source';
  String wipeEventsBody(int n, String name) => _it
      ? (n == 1
            ? 'Verrà eliminato 1 evento da "$name" ma l\'attività verrà mantenuta.\n\n'
            : 'Verranno eliminati tutti i $n eventi da "$name" ma l\'attività verrà mantenuta.\n\n')
      : (n == 1
            ? 'This will delete 1 event from "$name" but keep the asset itself.\n\n'
            : 'This will delete all $n events from "$name" but keep the asset itself.\n\n');

  // ── Asset Edit / Create — advanced (unlocked) fields ─────
  String get assetUnlockEdit => _it ? 'Sblocca tutti i campi' : 'Unlock all fields';
  String get assetLockEdit => _it ? 'Blocca campi avanzati' : 'Lock advanced fields';
  String get assetTypeFieldLabel => _it ? 'Tipo di asset' : 'Asset type';
  String get valuationMethodFieldLabel => _it ? 'Metodo di valutazione' : 'Valuation method';
  String get valuationMethodAutoHelp => _it
      ? 'Automatico: diventa "Manuale (eventi)" quando l\'asset ha una rivalutazione, torna "Prezzo di mercato" quando vengono rimosse tutte.'
      : 'Automatic: becomes "Event-driven (manual)" when the asset has a revalue, reverts to "Market price" when all are removed.';
  String get taxRateOverrideLabel => _it ? 'Aliquota fiscale (%)' : 'Tax rate (%)';
  String get includeInSavingsLabel => _it ? 'Includi nei risparmi' : 'Include in savings';
  String get currencyFieldLabel => _it ? 'Valuta (3 lettere)' : 'Currency (3 letters)';

  // ── Composition editor ───────────────────────────────────
  String get compositionEditTooltip => _it ? 'Modifica composizione' : 'Edit composition';
  String get compositionRefreshTooltip => _it ? 'Aggiorna dal mercato' : 'Refresh from market';
  String get compositionEntryName => _it ? 'Nome' : 'Name';
  String get compositionEntryWeight => _it ? 'Peso (%)' : 'Weight (%)';
  String get compositionAddRow => _it ? 'Aggiungi riga' : 'Add row';
  String get compositionWeightWarning => _it ? 'La somma dei pesi non è 100%' : 'Weights don\'t sum to 100%';
  String assetTypeLabel(AssetType t) => switch (t) {
    AssetType.stock => _it ? 'Azione' : 'Stock',
    AssetType.stockEtf => _it ? 'ETF azionario' : 'Stock ETF',
    AssetType.bondEtf => _it ? 'ETF obbligazionario' : 'Bond ETF',
    AssetType.commEtf => _it ? 'ETF materie prime' : 'Commodity ETF',
    AssetType.goldEtc => _it ? 'ETC oro' : 'Gold ETC',
    AssetType.monEtf => _it ? 'ETF monetario' : 'Money-market ETF',
    AssetType.crypto => _it ? 'Cripto' : 'Crypto',
    AssetType.cash => _it ? 'Liquidità' : 'Cash',
    AssetType.pension => _it ? 'Fondo pensione' : 'Pension',
    AssetType.deposit => _it ? 'Deposito' : 'Deposit',
    AssetType.realEstate => _it ? 'Immobile' : 'Real estate',
    AssetType.alternative => _it ? 'Alternativo' : 'Alternative',
    AssetType.liability => _it ? 'Passività' : 'Liability',
  };
  String valuationMethodLabel(ValuationMethod m) => switch (m) {
    ValuationMethod.marketPrice => _it ? 'Prezzo di mercato' : 'Market price',
    ValuationMethod.eventDriven => _it ? 'Manuale (eventi)' : 'Event-driven (manual)',
  };

  // ── Asset Event Edit ─────────────────────────────────────
  String get editEventTitle => _it ? 'Modifica evento' : 'Edit Event';
  String get newEventTitle => _it ? 'Nuovo evento' : 'New Event';
  String get eventTypeLabel => _it ? 'Tipo evento *' : 'Event Type *';
  String get dateRequired => _it ? 'Data *' : 'Date *';
  String get quantityLabel => _it ? 'Quantità *' : 'Quantity *';
  String get commissionLabel => _it ? 'Commissione' : 'Commission';
  String get rawImportData => _it ? 'Dati importazione grezzi' : 'Raw Import Data';
  String get saveChanges => _it ? 'Salva modifiche' : 'Save Changes';
  String get createEvent => _it ? 'Crea evento' : 'Create Event';
  String get deleteEventTitle => _it ? 'Elimina evento?' : 'Delete Event?';
  String rateLabel2(String base, String cur) => _it ? 'Tasso $base/$cur' : 'Rate $base/$cur';
  String get exchangeRate => _it ? 'Tasso di cambio' : 'Exchange Rate';

  /// [example] is a rate spelled in the active number locale, so the hint
  /// matches what the field parses ("1,085000" in it_IT).
  String rateHint(String example) => _it ? 'es. $example' : 'e.g. $example';
  String get notApplicable => _it ? 'N/D' : 'N/A';
  String priceLabel(String suffix) => _it ? 'Prezzo$suffix *' : 'Price$suffix *';
  String totalAutoLabel(String suffix) => _it ? 'Totale$suffix (auto)' : 'Total$suffix (auto)';
  String amountLabel(String suffix) => _it ? 'Importo$suffix *' : 'Amount$suffix *';

  // ── Transaction Edit ─────────────────────────────────────
  String get editTransactionTitle => _it ? 'Modifica transazione' : 'Edit Transaction';
  String get newTransactionTitle => _it ? 'Nuova transazione' : 'New Transaction';
  String get fullDescription => _it ? 'Descrizione completa' : 'Full Description';
  String get balanceAfter => _it ? 'Saldo successivo' : 'Balance After';
  String get statusLabel => _it ? 'Stato' : 'Status';
  String get cancelledLabel => _it ? 'Annullata' : 'Cancelled';

  /// Single source of truth for the user-visible name of a [TransactionStatus].
  /// English keeps the lowercase words the status dropdown always showed
  /// (the integration walkthrough picks 'pending' by its text).
  String transactionStatusName(TransactionStatus status) => switch (status) {
    TransactionStatus.pending => _it ? 'In attesa' : 'pending',
    TransactionStatus.settled => _it ? 'Contabilizzata' : 'settled',
    TransactionStatus.cancelled => _it ? 'Annullata' : 'cancelled',
  };
  String get noOpLabel => _it ? 'Compensata' : 'No-op';
  String adjustedForLabel(String name) => _it ? 'Rettifica: $name' : 'Adjusted: $name';
  String reimbForLabel(String name) => _it ? 'Rimborso $name' : '$name reimb.';
  String savingForLabel(String name) => _it ? 'Risparmio per $name' : 'Saving for $name';
  String financedForLabel(String name) => _it ? 'Finanziato: $name' : 'Financed: $name';
  String get adjustmentBadge => _it ? 'Rettifica' : 'Adjustment';
  String get createTransaction => _it ? 'Crea transazione' : 'Create Transaction';
  String get deleteTransactionTitle => _it ? 'Elimina transazione?' : 'Delete Transaction?';

  /// The tooltip of a ledger row's menu: the transaction editor's actions,
  /// one tap away.
  String get transactionActionsTooltip => _it ? 'Azioni' : 'Actions';

  // ── Account-detail ledger filter ─────────────────────────
  String get filterTitle => _it ? 'Filtri' : 'Filters';
  String get filterNone => _it ? 'Nessun filtro' : 'No filters';
  String get filterType => _it ? 'Tipo' : 'Type';
  String get filterShowOnly => _it ? 'Mostra solo' : 'Show only';
  String get filterHide => _it ? 'Nascondi' : 'Hide';
  String get filterKindInflow => _it ? 'Entrate' : 'Inflows';
  String get filterKindOutflow => _it ? 'Uscite' : 'Outflows';
  String get filterKindNoOp => _it ? 'Compensate' : 'No-ops';
  String get filterKindCancelled => _it ? 'Annullate' : 'Cancelled';
  String get filterKindTransfer => _it ? 'Trasferimenti' : 'Transfers';
  String get filterKindAdjustment => _it ? 'Rettifiche' : 'Adjustments';
  String get filterDateRange => _it ? 'Periodo' : 'Date range';
  String get filterDateStart => _it ? 'Data inizio' : 'Start date';
  String get filterDateEnd => _it ? 'Data fine' : 'End date';
  String get filterToday => _it ? 'Oggi' : 'Today';
  String get filterAmountRange => _it ? 'Importo' : 'Amount';
  String get filterAnyAmount => _it ? 'Qualsiasi importo' : 'Any amount';
  String get filterAmountMin => _it ? 'Min' : 'Min';
  String get filterAmountMax => _it ? 'Max' : 'Max';
  String get filterAmountDirBoth => _it ? 'Entrambi' : 'Both';
  String get filterAmountInside => _it ? 'Dentro' : 'Inside';
  String get filterAmountOutside => _it ? 'Fuori' : 'Outside';
  String get filterTextSection => _it ? 'Testo' : 'Text';
  String get filterTextContains => _it ? 'Contiene' : 'Contains';
  String get filterTextExcludes => _it ? 'Non contiene' : "Doesn't contain";
  String get filterClearAll => _it ? 'Azzera filtri' : 'Clear filters';
  String get filterApply => _it ? 'Applica' : 'Apply';
  String get filterAnyDate => _it ? 'Qualsiasi data' : 'Any date';

  // ── Capex / Adjustments ──────────────────────────────────

  // ── Capex Detail ─────────────────────────────────────────
  String get entriesRegenerated => _it ? 'Voci rigenerate.' : 'Entries regenerated.';
  String get savingEvents => _it ? 'Eventi risparmio' : 'Saving Events';
  String get tooltipAddReimbursement => _it ? 'Aggiungi rimborso' : 'Add Reimbursement';
  String get enableReimbursements => _it ? 'Abilita rimborsi' : 'Enable Reimbursements';
  String get addReimbursementTitle => _it ? 'Aggiungi rimborso' : 'Add Reimbursement';
  String get deleteAdjustmentTitle => _it ? 'Elimina aggiustamento?' : 'Delete Adjustment?';
  String deleteAdjustmentConfirm(String n) => _it
      ? 'Eliminare "$n" e tutte le voci?\nQuesta operazione non può essere annullata.'
      : 'Delete "$n" and all its entries?\nThis cannot be undone.';
  String get totalLabel => _it ? 'Totale' : 'Total';
  String get spreadLabel => _it ? 'Distribuzione' : 'Spread';
  String get reimbursement => _it ? 'Rimborso' : 'Reimbursement';

  // ── Extraordinary Events (unified Adjustments redesign) ──
  String get eventKindSection => _it ? 'Tipo di evento' : 'Event kind';
  String get eventDirectionLabel => _it ? 'Direzione' : 'Direction';
  String get eventDirectionInflow => _it ? 'Entrata' : 'Inflow';
  String get eventDirectionOutflow => _it ? 'Uscita' : 'Outflow';
  String get eventTreatmentLabel => _it ? 'Trattamento' : 'Treatment';
  String get eventTreatmentInstant => _it ? 'Istantaneo' : 'Instant';
  String get eventTreatmentSpread => _it ? 'Dilazionato' : 'Spread';
  String get eventEphemeralLabel => _it ? 'Effimero (linea di credito)' : 'Ephemeral (line of credit)';
  String get eventEphemeralHelp => _it
      ? 'Soldi che non hai ma puoi spendere: contribuiscono alla Liquidità ma non ai Risparmi.'
      : 'Money you don\'t have but can spend: contributes to Cash but not Saving.';
  String get eventBasicsSection => _it ? 'Dettagli' : 'Basics';
  String get eventDateLabel => _it ? "Data dell'evento" : 'Event date';
  String get eventSpreadSection => _it ? 'Dilazione' : 'Spread';
  String get eventNotesSection => _it ? 'Note' : 'Notes';
  String get notesOptional => _it ? 'Note (opzionale)' : 'Notes (optional)';
  String get stepFrequencyLabel => _it ? 'Frequenza' : 'Frequency';
  String get stepCountLabel => _it ? 'Numero passi' : 'Step count';
  String get spreadStartLabel => _it ? 'Inizio dilazione' : 'Spread start';
  String spreadPreview(int n, String amt) =>
      _it ? (n == 1 ? '1 passo × $amt' : '$n passi × $amt') : (n == 1 ? '1 step × $amt' : '$n steps × $amt');
  String spreadNetOfReimbursed(String amt) => _it ? 'Al netto di $amt di rimborsi' : 'Net of $amt reimbursed';
  String get freqWeekly => _it ? 'Settimanale' : 'Weekly';
  String get freqMonthly => _it ? 'Mensile' : 'Monthly';
  String get freqQuarterly => _it ? 'Trimestrale' : 'Quarterly';
  String get freqYearly => _it ? 'Annuale' : 'Yearly';
  String freqLabel(StepFrequency f) => switch (f) {
    StepFrequency.weekly => freqWeekly,
    StepFrequency.monthly => freqMonthly,
    StepFrequency.quarterly => freqQuarterly,
    StepFrequency.yearly => freqYearly,
  };
  String get adjustmentsInfoTitle => _it ? 'Cosa sono gli aggiustamenti' : 'What these events are';
  String get adjustmentsInfoBody => _it
      ? 'Entrate e uscite straordinarie che non riflettono la tua capacità di risparmio '
            'quotidiana: eredità, donazioni, acquisti eccezionali, grandi ristrutturazioni. '
            'Vengono esclusi dal segnale di risparmio regolare. Le spese possono essere '
            'dilazionate nel tempo (es. auto su più anni) o tenute come evento istantaneo.'
      : 'Extraordinary inflows and outflows that don\'t reflect your day-to-day saving '
            'capacity: inheritances, donations, exceptional purchases, major renovations. '
            'They\'re excluded from the regular saving signal. Expenses can be spread over '
            'time (e.g. a car over several years) or kept as a one-shot event.';
  String get addEventEntryTitle => _it ? 'Aggiungi voce' : 'Add entry';
  String get regenerateEntries => _it ? 'Rigenera voci' : 'Regenerate entries';
  String get noEntriesYet => _it ? 'Nessuna voce' : 'No entries yet';
  String get moveEntriesTooltip => _it ? 'Sposta su un\'altra entrata' : 'Move to another inflow';
  String moveEntriesTitle(int n) =>
      _it ? (n == 1 ? 'Sposta 1 voce su' : 'Sposta $n voci su') : (n == 1 ? 'Move 1 entry to' : 'Move $n entries to');
  String entriesMoved(int n, String name) => _it
      ? (n == 1 ? '1 voce spostata su $name' : '$n voci spostate su $name')
      : (n == 1 ? '1 entry moved to $name' : '$n entries moved to $name');
  String noMoveTargets(String currency) => _it ? 'Nessun\'altra entrata straordinaria in $currency' : 'No other inflow adjustment in $currency';
  String get descriptionOptional => _it ? 'Descrizione (opz.)' : 'Description (optional)';
  String get dateLabel => _it ? 'Data' : 'Date';

  // ── Capex Edit ───────────────────────────────────────────
  String get editAdjustmentTitle => _it ? 'Modifica aggiustamento' : 'Edit Adjustment';
  String get newAdjustmentTitle => _it ? 'Nuovo aggiustamento' : 'New Adjustment';

  // ── Capex Screen ────────────────────────────────────────

  // ── Income ───────────────────────────────────────────────
  String get noIncomeYet => _it
      ? 'Nessun record reddito.\nAggiungi voci o incolla da Excel (Ctrl/⌘+V).'
      : 'No income records yet.\nAdd entries or paste from Excel (Ctrl/⌘+V).';
  String get addIncomeTitle => _it ? 'Aggiungi reddito' : 'Add Income';
  String get editIncomeTitle => _it ? 'Modifica reddito' : 'Edit Income';
  String get incomeTypeLabel => _it ? 'Tipo' : 'Type';
  String get incomeTypeIncome => _it ? 'Reddito' : 'Income';
  String get incomeTypeRefund => _it ? 'Rimborso' : 'Refund';
  String get incomeTypePensionContribution => _it ? 'Contributo previdenziale' : 'Pension contribution';

  /// Single source of truth for the user-visible name of an [IncomeType].
  /// Every screen showing an income type must go through this.
  String incomeTypeName(IncomeType type) => switch (type) {
    IncomeType.income => incomeTypeIncome,
    IncomeType.refund => incomeTypeRefund,
    IncomeType.pensionContribution => incomeTypePensionContribution,
  };
  String get incomeTypeDetection => _it ? 'Rilevamento tipo di reddito' : 'Income Type Detection';
  String get mapIncomeTypes =>
      _it ? 'Mappa valori in Reddito / Rimborso / Contributo previdenziale:' : 'Map values to Income / Refund / Pension contribution:';
  String get incomeTypeAllRequired => _it ? 'Assegna ogni valore a un tipo.' : 'Tag every value with a type.';
  String get flagAsIncomeTooltip => _it ? 'Segna come reddito' : 'Flag as Income';
  String get flagAsIncomeTitle => _it ? 'Segna come reddito' : 'Flag as Income';
  String get incomeFlaggedSnack => _it ? 'Transazione aggiunta al reddito' : 'Transaction added to income';
  String incomeFlaggedSplitSnack(int n) => _it
      ? (n == 1 ? 'Aggiunta 1 voce di reddito' : 'Aggiunte $n voci di reddito')
      : (n == 1 ? 'Added 1 income entry' : 'Added $n income entries');
  String get incomeSplitHint => _it
      ? 'Suddividi l\'importo tra i tipi. La somma deve corrispondere al totale.'
      : 'Split the amount across types. The parts must add up to the total.';
  String get incomeSplitAssignRemainder => _it ? 'Assegna il rimanente' : 'Assign the remaining amount';
  String get incomeSplitInvalidAmount => _it ? 'Importo non valido' : 'Invalid amount';
  String get incomeSplitOverAllocated => _it ? 'Eccedenza: ' : 'Over by: ';
  String get spreadSpendingMenu => _it ? 'Spalma spesa' : 'Spread spending';
  String get assignToCreditLineMenu => _it ? 'Assegna a una linea di credito…' : 'Assign to a credit line…';

  // ── Refunds of expenses ──
  String get markAsRefundMenu => _it ? 'Segna come rimborso…' : 'Mark as a refund…';
  String refundForLabel(String expense) => _it ? 'Rimborso: $expense' : 'Refund: $expense';
  String refundForManyLabel(int n) => _it ? 'Rimborso di $n spese' : 'Refund of $n expenses';
  String refundedNetLabel(String net) => _it ? 'Netto: $net' : 'Net: $net';
  String get refundPickTitle => _it ? 'Scegli le spese rimborsate' : 'Pick the expenses refunded';
  String get refundPartLabel => _it ? 'Importo del rimborso' : 'Refund amount';
  String refundPartFree(String left) => _it ? 'Ancora libero: $left' : 'Still free: $left';
  String get refundAllocateTitle => _it ? 'Quanto rimborsa di ogni spesa' : 'How much of each expense it pays back';
  String refundLeftOf(String left, String total) => _it ? 'Rimborso da usare: $left di $total' : 'Refund left to use: $left of $total';
  String refundExpenseLeft(String left) => _it ? 'Da rimborsare: $left' : 'Not refunded yet: $left';
  String get refundTooMuch => _it ? 'Più di quanto resta' : 'More than what is left';
  String refundOverExpenses(String part, String room) => _it
      ? 'Il rimborso ($part) supera le spese scelte ($room): scegli altre spese o usane solo una parte'
      : 'The refund ($part) is more than the expenses picked ($room): pick more expenses, or use only part of it';

  // The refund picker's bar: what linking would do, or why it cannot.
  String get refundPickTapHint => _it ? 'Tocca le spese che rimborsa' : 'Tap the expenses it pays back';
  String get refundPartMissing => _it ? 'Scrivi quanto è il rimborso' : 'Say how much the refund is';
  String get refundFixAmount => _it ? "Correggi l'importo del rimborso" : 'Fix the refund amount';
  String refundOnOne(String amount, String expense, String left) =>
      _it ? '$amount su $expense · restano $left da rimborsare' : '$amount on $expense · $left still to come back';
  String refundOnOneInFull(String amount, String expense) =>
      _it ? '$amount su $expense · rimborsata tutta' : '$amount on $expense · paid back in full';
  String refundOnMany(String amount, int n) => _it ? '$amount su $n spese' : '$amount on $n expenses';
  String refundUseOnly(String amount) => _it ? 'Usa solo $amount' : 'Use only $amount';
  String get refundEditAmounts => _it ? 'Modifica importi' : 'Edit amounts';
  String refundFromPayslip(String day) => _it ? 'Rimborso in busta paga del $day, già in Entrate' : 'Payslip refund of $day, already in Income';
  String refundSalaryRecorded(String day) => _it
      ? 'È già tutta in Entrate (record del $day): registra lì la parte di rimborso, come Rimborso'
      : 'All of it is in Income already (record of $day): record the refund part there, as a Refund';

  // The refund picker's coverage filter: an insurance pays back a share of an
  // expense, the larger of the rest and its deductible not covered; the
  // filter looks for the expense a refund is of.
  String get refundCoverageFilter => _it ? 'Filtra per copertura' : 'Filter by coverage';
  String get refundCoveredLabel => _it ? 'Copertura' : 'Covered';
  String get refundDeductibleLabel => _it ? 'Franchigia' : 'Deductible';
  String get refundCoveredInvalid => _it ? 'Tra 0 e 100' : 'Between 0 and 100';
  String refundCoverageSearch(String expense, String tolerance, String? minimum) => _it
      ? 'Cerca le spese da $expense (±$tolerance)${minimum == null ? '' : ' · $minimum'}'
      : 'Looking for expenses of $expense (±$tolerance)${minimum == null ? '' : ' · $minimum'}';
  String refundCoverageMinimum(String? uncovered, String deductible) => _it
      ? (uncovered == null ? 'franchigia $deductible' : 'scoperto $uncovered, minimo $deductible')
      : (uncovered == null ? 'deductible $deductible' : '$uncovered not covered, at least $deductible');
  String get refundCoverageNoMatch => _it
      ? "Nessuna spesa corrisponde a questa copertura: prova un'altra percentuale o franchigia, oppure togli il filtro"
      : 'No expense matches this coverage: try another percentage or deductible, or turn the filter off';
  String refundLeftToAssign(String left) =>
      _it ? 'Il rimborso va usato tutto: restano $left da assegnare.' : 'All of the refund is to be used: $left left to assign.';
  String beforeRefundsNote(String gross) => _it ? 'prima dei rimborsi: $gross' : 'before refunds: $gross';
  String refundNotUsedNote(String whole) => _it ? 'non ancora usato, su $whole' : 'not used yet, of $whole';
  String get refundLink => _it ? 'Collega' : 'Link';
  String refundLinkedSnack(int n) => _it
      ? (n == 1 ? 'Rimborso collegato a 1 spesa' : 'Rimborso collegato a $n spese')
      : (n == 1 ? 'Refund linked to 1 expense' : 'Refund linked to $n expenses');
  String get refundNothingLeft => _it ? 'Questo rimborso è già usato per intero.' : 'All of this refund is used already.';
  String get refundLinkRefused => _it
      ? 'Non collegato: non ci sta più in ciò che resta del rimborso o delle spese. Riprova.'
      : 'Not linked: it no longer fits in what is left of the refund or of the expenses. Try again.';
  String get refundsOfExpense => _it ? 'Rimborsi' : 'Refunds';
  String get expensesOfRefund => _it ? 'Spese rimborsate' : 'Expenses paid back';
  // The Saving total's share of the refunds linked to expenses: owed back from
  // each expense's day until the refund comes.
  String get refundsOwedSeries => _it ? 'Rimborsi in arrivo' : 'Refunds to come';
  String get unlinkRefund => _it ? 'Scollega' : 'Unlink';
  // Editing a link: what it pays back, or its refund moved to other expenses.
  String get refundLinkEdit => _it ? 'Modifica collegamento' : 'Edit link';
  String get refundLinkEditTitle => _it ? 'Collegamento del rimborso' : 'Refund link';
  String refundLinkAtMost(String max) => _it ? 'Al massimo $max' : 'At most $max';
  String get refundRelink => _it ? 'Collega ad altre spese' : 'Link to other expenses';
  String refundRelinkFrom(String expense) => _it ? 'Sostituisce il collegamento a $expense' : 'Replaces its link to $expense';
  String get refundLinkUpdatedSnack => _it ? 'Collegamento del rimborso aggiornato' : 'Refund link updated';
  String get refundLinkNotCounted => _it
      ? 'Non conteggiato: il registro spiega già una delle due righe, o non ci sta più'
      : 'Not counted: the ledger explains one of its rows otherwise, or it no longer fits';
  String payslipRefundOn(String date) => _it ? 'Rimborso in busta paga del $date' : 'Payslip refund of $date';
  String refundUsedFor(int n) =>
      _it ? (n == 1 ? 'usato per 1 spesa' : 'usato per $n spese') : (n == 1 ? 'used for 1 expense' : 'used for $n expenses');
  String offsetEditConflict(String linked) => _it
      ? 'Ha rimborsi collegati per $linked: scollegali prima di cambiarne importo, valuta, tipo o stato.'
      : 'It has $linked of linked refunds: unlink them before changing its amount, currency, type or status.';
  String get assignToCreditLineTitle => _it ? 'Assegna a una linea di credito' : 'Assign to a credit line';
  String get creditLineLabel => _it ? 'Linea di credito' : 'Credit line';
  String assignToCreditLineBody(String amount) => _it
      ? 'L\'uscita di $amount sarà registrata come utilizzo della linea di credito scelta.'
      : 'The $amount outflow will be recorded as a drawdown of the chosen credit line.';
  String get noCreditLinesAvailable => _it
      ? 'Nessuna linea di credito: aggiungila in Aggiustamenti, come entrata istantanea effimera.'
      : 'No credit line yet: add one in Adjustments, as an instant ephemeral inflow.';
  String get assignedToCreditLineSnack => _it ? 'Assegnata alla linea di credito' : 'Assigned to the credit line';
  String get assign => _it ? 'Assegna' : 'Assign';
  String get duplicateAdjustmentTitle => _it ? 'Rettifica già presente' : 'Adjustment already exists';
  String duplicateAdjustmentBody(int count, String amount) => _it
      ? (count == 1
            ? 'Esiste già una rettifica di $amount in questa data su questa entrata. Aggiungerne un\'altra?'
            : 'Esistono già $count rettifiche di $amount in questa data su questa entrata. Aggiungerne un\'altra?')
      : (count == 1
            ? 'An adjustment of $amount already exists on this date for this inflow. Add another?'
            : '$count adjustments of $amount already exist on this date for this inflow. Add another?');
  String get addAnyway => _it ? 'Aggiungi comunque' : 'Add anyway';
  String get invalidDateOrAmount => _it ? 'Data o importo non valido' : 'Invalid date or amount';
  String get deleteIncomeTitle => _it ? 'Elimina reddito?' : 'Delete Income?';
  String deleteIncomeConfirm(String amt, String cur, String d) => _it ? 'Eliminare $amt $cur del $d?' : 'Delete $amt $cur from $d?';

  /// [example] is a date spelled in the active locale's short format: the
  /// order the field is read in (month first under en_US).
  String dateFormatHint(String example) => _it ? 'Data (es. $example)' : 'Date (e.g. $example)';
  String get importFromFileTooltip => _it ? 'Importa da file' : 'Import from file';

  // ── Income Adjustment Detail ──────────────────────────────

  // ── Income Adjustment Edit ────────────────────────────────
  String get remaining => _it ? 'Rimanente: ' : 'Remaining: ';
  String get expense => _it ? 'Spesa' : 'Expense';

  // ── Import Screen ────────────────────────────────────────
  String get importTitle => _it ? 'Importa' : 'Import';
  String get selectSheetTitle => _it ? 'Seleziona foglio' : 'Select Sheet';
  String get openFile => _it ? 'Apri file' : 'Open File';
  String get pasteFromClipboard => _it ? 'Incolla dagli appunti' : 'Paste from Clipboard';
  String get clipboardData => _it ? 'Dati appunti' : 'Clipboard data';
  String get importAs => _it ? 'Importa come: ' : 'Import as: ';
  String get importTypeTransaction => _it ? 'Transazione' : 'Transaction';
  String get importTypeAssetEvent => _it ? 'Evento attività' : 'Asset Event';
  String get importTypeIncome => _it ? 'Reddito' : 'Income';

  /// Map internal field names to user-facing labels.
  String fieldLabel(String field) => switch (field) {
    'date' => _it ? 'Data operazione' : 'Operation Date',
    'valueDate' => _it ? 'Data valuta' : 'Value Date',
    'amount' => _it ? 'Importo' : 'Amount',
    'description' => _it ? 'Descrizione' : 'Description',
    'currency' => _it ? 'Valuta' : 'Currency',
    'status' => _it ? 'Stato' : 'Status',
    'isin' => 'ISIN',
    'type' => _it ? 'Tipo' : 'Type',
    'quantity' => _it ? 'Quantità' : 'Quantity',
    'price' => _it ? 'Prezzo' : 'Price',
    'exchangeRate' => _it ? 'Tasso di cambio' : 'Exchange Rate',
    'commission' => _it ? 'Commissione' : 'Commission',
    'balanceAfter' => _it ? 'Saldo dopo' : 'Balance After',
    'orderRef' => _it ? 'Riferimento ordine' : 'Order Reference',
    _ => field,
  };

  String get valueDateDefaultsToOperationDate => _it
      ? 'Facoltativa: se non mappata vale la data operazione. Se la data reale è nel testo, ricavala con una divisione colonna (regex + colonna di riserva).'
      : 'Optional: defaults to the operation date. If the real date is inside a text column, derive it with a column split (regex + fallback column).';
  String get operationDateIsBankColumn => _it
      ? 'La data operazione è la data di contabilizzazione della banca: ordina l\'estratto e delimita gli import. Deve essere una colonna dell\'estratto, non una derivata; la data reale va nella data valuta.'
      : 'The operation date is the bank\'s booking date: it orders the statement and bounds imports. It must be a statement column, not a derived one; the real date goes into the value date.';
  String get rowFiltersStoredRowsNote => _it
      ? 'Filtri applicati all\'import originale (sola lettura): le righe escluse non sono state salvate e non possono tornare; modificarli qui non ha senso.'
      : 'Filters applied at the original import (read-only): excluded rows were never stored and cannot come back; editing them here has no meaning.';
  String get numberFormatRequiredForRerun => _it
      ? 'Questo conto non ha un formato numerico salvato. Scegli quello usato dall\'estratto conto originale (viene salvato).'
      : 'This account has no saved number format. Choose the one the original statement used (it will be saved).';
  String get numberFormatChoose => _it ? 'Scegli…' : 'Choose…';
  String get sourceStoredRows => _it ? 'Origine: dati salvati del conto' : 'Source: stored account data';
  String get rerunImportFromStored => _it ? 'Rielabora import dai dati salvati' : 'Re-run import from stored data';
  String get rerunImportNoStoredRows =>
      _it ? 'Nessuna transazione importata da rielaborare in questo conto.' : 'No imported transactions to re-run in this account.';
  String rerunImportBanner(int n) => _it
      ? 'Rielaborazione di ${n == 1 ? '1 transazione' : '$n transazioni'} dai dati salvati: nessun file necessario, le righe inserite a mano restano intatte.'
      : 'Re-running ${n == 1 ? '1 transaction' : '$n transactions'} from stored data: no file needed, manually entered rows are kept.';

  String get skipRows => _it ? 'Salta righe: ' : 'Skip rows: ';
  String get skipRowsHelp => _it ? 'Salta N righe prima della riga di intestazione' : 'Skip N rows before the header row';
  String get noHeaderRow => _it ? 'Nessuna riga di intestazione (usa numeri di colonna)' : 'No header row (use column numbers)';
  String mapColumnsTitle(int c, int r) => _it
      ? 'Mappa colonne (${c == 1 ? '1 colonna' : '$c colonne'}, ${r == 1 ? '1 riga' : '$r righe'})'
      : 'Map columns (${c == 1 ? '1 column' : '$c columns'}, ${r == 1 ? '1 row' : '$r rows'})';
  String get unmappedHelp => _it ? 'Le colonne non mappate vengono salvate come metadati' : 'Unmapped columns are stored as metadata';
  String previewRows(int n) =>
      _it ? (n == 1 ? 'Anteprima (1 riga)' : 'Anteprima ($n righe)') : (n == 1 ? 'Preview (1 row)' : 'Preview ($n rows)');
  String hiddenRows(int n) =>
      _it ? (n == 1 ? '⋯ 1 riga nascosta ⋯' : '⋯ $n righe nascoste ⋯') : (n == 1 ? '⋯ 1 row hidden ⋯' : '⋯ $n rows hidden ⋯');
  String get showAllRows => _it ? 'Mostra tutte' : 'Show all';
  String get showLessRows => _it ? 'Mostra meno' : 'Show less';
  String get addColumn => _it ? 'Aggiungi colonna' : 'Add column';

  // ── Refine rows & columns panel (import wizard) ──
  String get refineRowsColumns => _it ? 'Affina righe e colonne' : 'Refine rows & columns';
  String get refineRowsColumnsHelp =>
      _it ? 'Filtra le righe e dividi le colonne prima di mappare' : 'Filter rows and split columns before mapping';
  String get rowFilters => _it ? 'Filtri righe' : 'Row filters';
  String get rowFiltersHelp => _it ? 'Mantieni solo le righe che soddisfano queste condizioni' : 'Keep only rows that satisfy these conditions';
  String get addFilter => _it ? 'Aggiungi filtro' : 'Add filter';
  String get columnSplits => _it ? 'Dividi colonne' : 'Column splits';
  String get columnSplitsHelp => _it
      ? 'Dividi una colonna in nuove colonne mappabili. Un nome per ogni parte; lascia vuoto per saltare (es. ",,periodo").'
      : 'Split a column into new mappable columns. One name per part; leave blank to skip a part (e.g. ",,period").';
  String get addSplit => _it ? 'Aggiungi divisione' : 'Add split';
  String get splitFallbackColumn => _it ? 'Se non corrisponde, usa la colonna' : 'If no match, use column';
  String get splitFallbackNone => _it ? '— lascia vuoto —' : '— leave empty —';
  String get splitByWhitespace => _it ? 'Spazi' : 'Whitespace';
  String get splitByDelimiter => _it ? 'Delimitatore' : 'Delimiter';
  String get splitByRegex => _it ? 'Regex' : 'Regex';
  String get newColumnNames => _it ? 'Nomi nuove colonne (separati da virgola)' : 'New column names (comma-separated)';
  String get splitPreviewLabel => _it ? 'Risultato' : 'Result';
  String get splitNoMatch => _it ? 'nessuna riga corrisponde' : 'no rows match';
  String get splitDelimiter => _it ? 'Delimitatore' : 'Delimiter';
  String get splitPattern => _it ? 'Espressione (gruppi di cattura)' : 'Pattern (capture groups)';
  String get matchAll => _it ? 'Tutte' : 'All';
  String get matchAny => _it ? 'Qualsiasi' : 'Any';
  String get filterOpContains => _it ? 'contiene' : 'contains';
  String get filterOpNotContains => _it ? 'non contiene' : 'does not contain';
  String get filterOpEquals => _it ? 'uguale a' : 'equals';
  String get filterOpNotEquals => _it ? 'diverso da' : 'not equals';
  String get filterOpMatches => _it ? 'corrisponde (regex)' : 'matches (regex)';
  String get filterOpNotMatches => _it ? 'non corrisponde (regex)' : 'does not match (regex)';
  String get missingDateMapping => _it ? 'Mappa la colonna data prima di importare' : 'Map the date column before importing';
  String get missingAmountMapping => _it ? 'Mappa la colonna importo prima di importare' : 'Map the amount column before importing';
  String get balancePerRow => _it ? 'Saldo per riga' : 'Balance per row';
  String get balancePerRowHelp => _it ? 'Come calcolare il saldo per ogni transazione' : 'How to compute balanceAfter for each transaction';
  String get balanceFromColumn => _it ? 'Da colonna' : 'From column';
  String get filterColumn => _it ? 'Colonna filtro' : 'Filter column';
  String get selectColumn => _it ? 'Seleziona colonna' : 'Select column';
  String get fileEmpty => _it ? 'Il file è vuoto o non ha righe dati.' : 'File is empty or has no data rows.';
  String fileEmptyAfterSkip(int n) => _it
      ? 'Il file è vuoto dopo aver saltato ${n == 1 ? '1 riga' : '$n righe'}.'
      : 'File is empty after skipping ${n == 1 ? '1 row' : '$n rows'}.';
  String errorReparsingFile(Object e) => _it ? 'Errore nel riparsificare il file: $e' : 'Error re-parsing file: $e';
  String get pdfNoTextLayer => _it
      ? 'Il PDF non contiene testo leggibile (probabilmente una scansione). Importa il CSV/XLSX della banca.'
      : 'This PDF has no readable text (likely a scan). Import the bank\'s CSV/XLSX export instead.';
  String get pdfEncrypted => _it
      ? 'Il PDF è protetto da password: rimuovi la password o esporta in CSV/XLSX.'
      : 'PDF is password-protected. Remove the password or export to CSV/XLSX.';
  String get pdfUnreadableText => _it
      ? 'Il testo del PDF è illeggibile (font incorporato senza tabella ToUnicode). Usa l\'export CSV/XLSX della banca.'
      : 'PDF text is unreadable (embedded font without a ToUnicode map). Use the bank\'s CSV/XLSX export instead.';
  String get pdfTableNotDetected => _it
      ? 'Non è stata trovata una tabella di transazioni nel PDF. Prova l\'export CSV/XLSX della banca.'
      : 'Could not detect a transaction table in this PDF. Try the bank\'s CSV/XLSX export instead.';
  String get clipboardEmpty => _it ? 'Appunti vuoti' : 'Clipboard is empty';
  String get noDataRowsClipboard => _it ? 'Nessuna riga dati negli appunti' : 'No data rows found in clipboard';
  String errorParsingClipboard(Object e) => _it ? 'Errore nel parsificare gli appunti: $e' : 'Error parsing clipboard: $e';
  String get selectAccount => _it ? 'Seleziona conto' : 'Select Account';
  String get importSummary => _it ? 'Riepilogo importazione' : 'Import Summary';
  String get numberFormatLabel => _it ? 'Formato numeri' : 'Number format';
  String sourceFile(String name) => _it ? 'Origine: $name' : 'Source: $name';
  String get clipboard => _it ? 'Appunti' : 'Clipboard';
  String rowCount(int n) => _it ? 'Righe: $n' : 'Rows: $n';
  String get targetAssetEvents => _it ? 'Eventi attività' : 'Asset Events';
  String get targetTransactions => _it ? 'Transazioni' : 'Transactions';
  String targetLabel(String t) => _it ? 'Destinazione: $t' : 'Target: $t';
  String get mappingsLabel => _it ? 'Mappature:' : 'Mappings:';
  String get assetsAndExchange => _it ? 'Attività & Borsa:' : 'Assets & Exchange:';
  String get lookingUpExchanges => _it ? 'Ricerca borse...' : 'Looking up exchanges...';
  String get defaultExchange => _it ? 'Borsa predefinita: ' : 'Default exchange: ';
  String get auto => 'Auto';
  String get notFound => _it ? '(non trovato)' : '(not found)';
  String importingProgress(int done, int total) => _it ? 'Importazione $done / $total righe...' : 'Importing $done / $total rows...';
  String get importButton => _it ? 'Importa' : 'Import';
  String get savedConfigDetected => _it ? 'Configurazione salvata trovata per questo conto' : 'Saved configuration detected for this account';
  String get headerPreviewTitle => _it ? 'Anteprima file' : 'File preview';
  String get headerPreviewHelp => _it
      ? 'Verifica che le intestazioni siano allineate. Se le righe non corrispondono, usa "Modifica" per regolare "Salta righe".'
      : 'Check that the headers line up. If rows look off, tap "Let me edit" to adjust skip rows.';
  String get letMeEdit => _it ? 'Modifica' : 'Let me edit';
  String get noAccountsCreate => _it ? 'Nessun conto. Creane uno prima.' : 'No accounts yet. Create one first.';
  String get createAccount => _it ? 'Crea conto' : 'Create Account';
  String get newAccount => _it ? '+ Nuovo conto' : '+ New Account';
  String get createAsset => _it ? 'Crea attività' : 'Create Asset';
  // ── Import Result ───────────────────────────────────────
  String get importComplete => _it ? 'Importazione completata' : 'Import Complete';
  String get totalRowsLabel => _it ? 'Righe totali' : 'Total rows';
  String get importedLabel => _it ? 'Importate' : 'Imported';
  String get replacedOverlap => _it ? 'Sostituite (sovrapposizione)' : 'Replaced (overlap)';
  String get skippedLabel => _it ? 'Saltate' : 'Skipped';
  String andMore(int n) => _it ? '... e altri $n' : '... and $n more';
  String get importAnother => _it ? 'Importa un altro' : 'Import Another';
  String get done => _it ? 'Fatto' : 'Done';

  // ── Import Preview ──────────────────────────────────────
  String get importPreviewTitle => _it ? 'Anteprima importazione' : 'Import Preview';
  String get predictedBalance => _it ? 'Saldo previsto' : 'Predicted balance';
  String get importAmountSum => _it ? 'Somma importi' : 'Import amount sum';

  // ── Opening balance (a bank export that doesn't start at the account's
  // beginning): importing it as the account's whole history, the user states
  // the balance their bank shows, and the app works out an ordinary
  // transaction that brings it there — see TransactionService.planOpeningBalance.
  String actualBalanceOn(String date) => _it ? 'Saldo al $date' : 'Balance on $date';
  String get actualBalanceHelp => _it
      ? 'Se l\'estratto conto non parte dall\'inizio del conto, inserisci qui il saldo mostrato dalla banca: verrà aggiunta una transazione "Saldo iniziale" per la differenza.'
      : 'If the statement doesn\'t start at the account\'s beginning, enter the balance your bank shows here: an "Opening balance" transaction is added for the difference.';
  String get openingBalanceLabel => _it ? 'Saldo iniziale' : 'Opening balance';

  // ── Import amount-mode builder ──────────────────────────
  String get amountModeDirect => _it ? 'Diretto' : 'Direct';
  String get amountModeFormula => _it ? 'Formula' : 'Formula';
  String get amountModeBalance => _it ? 'Saldo Δ' : 'Balance Δ';
  String get amountModeDirectTooltip => _it ? 'Mappatura diretta della colonna' : 'Direct column mapping';
  String get amountModeFormulaTooltip => _it ? 'Combina più colonne (es. Entrate + Uscite)' : 'Combine multiple columns (e.g. Entrate + Uscite)';
  String get amountModeBalanceTooltip => _it ? 'Calcola l\'importo dalle differenze di saldo' : 'Compute amount from balance differences';
  String get previewLabel => _it ? 'Anteprima' : 'Preview';
  String get firstRowLabel => _it ? '(primo)' : '(first)';
  String get rowsToReplace => _it ? 'Righe da sostituire' : 'Rows to replace';
  String get parsedRowsLabel => _it ? 'Righe analizzate' : 'Parsed rows';
  String get computingPreview => _it ? 'Calcolo anteprima...' : 'Computing preview...';
  String get buysLabel => _it ? 'Acquisti' : 'Buys';
  String get sellsLabel => _it ? 'Vendite' : 'Sells';
  String get assetLabel => _it ? 'Attività' : 'Asset';

  // ── Column Mapper ───────────────────────────────────────
  String get modeLabel => _it ? 'Modalità: ' : 'Mode: ';
  String get modeHistoric => _it ? 'Storico' : 'Historic';
  String get modeCurrent => _it ? 'Attuale' : 'Current';
  String get dateHistoricFromFile =>
      _it ? 'Data dal file; prezzo e tasso di cambio se presenti' : 'Date from the file; price and exchange rate if present';
  String get dateDefaultsToday => _it ? 'La data predefinita è oggi, tasso auto-recuperato' : 'Date defaults to today, rate auto-fetched';
  String get qtyTimesPrice => _it ? 'quantità x prezzo' : 'quantity x price';
  String get amountDivQty => _it ? 'importo / quantità' : 'amount / quantity';
  String get autoCalc => _it ? 'Calcolo automatico' : 'Auto calc';
  String get autoCalcFromAmount => _it ? 'Calcolo automatico da importo' : 'Auto calc from amount';
  String get combineMultipleColumns => _it ? 'Combina più colonne' : 'Combine multiple columns';
  String get useSingleColumn => _it ? 'Usa colonna singola' : 'Use single column';
  String get sepLabel => _it ? 'Separatore:' : 'Sep:';
  String get fromColumn => _it ? 'Da colonna' : 'From column';
  String get fromSign => _it ? 'Dal segno (+/-)' : 'From sign (+/-)';
  String get buyLabel => _it ? 'Acquisto' : 'Buy';
  String get sellLabel => _it ? 'Vendita' : 'Sell';
  String get feeLabel => _it ? 'Commissione' : 'Fee';
  String get revalueLabel => _it ? 'Rivalutazione' : 'Revalue';

  /// Single source of truth for the user-visible name of an [EventType].
  String eventTypeName(EventType type) => switch (type) {
    EventType.buy => buyLabel,
    EventType.sell => sellLabel,
    EventType.revalue => revalueLabel,
  };
  String get importIntoSingleAsset => _it ? 'Importa in un singolo asset' : 'Import into single asset';
  String get importByIsin => _it ? 'Raggruppa per ISIN' : 'Group by ISIN';
  String get pickAssetForImport => _it ? 'Asset di destinazione' : 'Target asset';
  String get noAssetsAvailable => _it ? 'Nessun asset disponibile' : 'No assets available';
  String get singleAssetHelp => _it
      ? 'Tutte le righe vanno in un asset esistente; ISIN/quote/prezzo non richiesti'
      : 'All rows go into one existing asset; no ISIN/quantity/price needed';
  String get createEmptyAsset => _it ? 'Nuovo asset' : 'Create empty asset';
  String get noIntermediariesAvailable => _it ? 'Nessun intermediario; creane uno prima' : 'No intermediaries; create one first';
  String get signBasedHelp =>
      _it ? 'Quantità o importo negativo = Vendita, positivo = Acquisto' : 'Negative quantity or amount = Sell, positive = Buy';
  String get signBasedNegativeIsBuyLabel => _it ? 'Acquisti con segno negativo (flusso di cassa)' : 'Buys are negative (cash-flow convention)';
  String get computedLabel => _it ? 'Calcolato' : 'Computed';
  String get buySellAllRequired =>
      _it ? 'Ogni valore deve essere assegnato a Acquisto, Vendita o Commissione' : 'Every value must be assigned to Buy, Sell, or Fee';
  String get orderRefHelp => _it
      ? 'Opzionale: con la colonna mappata, le commissioni vengono unite alla transazione corrispondente. Senza, vengono ignorate.'
      : 'Optional: when mapped, fees are folded into the matching trade. Without it, fees are dropped.';

  String get revalueAmountSource => _it ? 'Importo per le righe Rivalutazione' : 'Amount for Revalue rows';
  String get revalueAmountSourceHint => _it ? 'Usa la mappatura importo principale' : 'Use the primary amount mapping';
  String get revalueAmountSourceNone => _it ? '— Importo principale —' : '— Primary amount —';
  String get revalueAmountSourceHelp => _it
      ? 'Le righe Rivalutazione (es. posizione individuale) leggono l\'importo da questa colonna (es. Saldo) invece che dalla colonna importo principale.'
      : 'Revalue rows (e.g. position snapshot) read their amount from this column (e.g. Balance) instead of the primary amount column.';

  // ── Allocation ───────────────────────────────────────────
  String get noMarketValues => _it ? 'Nessun valore di mercato disponibile.' : 'No market values available.';
  String get noData => _it ? 'Nessun dato' : 'No data';
  String get noDataYet => _it ? 'Nessun dato ancora.' : 'No data yet.';
  String get marketOpen => _it ? 'Mercato aperto' : 'Market open';
  String get marketClosed => _it ? 'Mercato chiuso' : 'Market closed';
  String get currentValue => _it ? 'Valore attuale' : 'Current Value';

  // ── Import wizard ──────────────────────────────────────────
  String get buySellDetection => _it ? 'Rilevamento Acquisto / Vendita' : 'Buy / Sell Detection';
  String get mapBuySell => _it ? 'Mappa valori in Acquisto / Vendita / Commissione:' : 'Map values to Buy / Sell / Fee:';
  String get feeCommission => _it ? 'Commissione' : 'Fee / Commission';
  String get balanceColumn => _it ? 'Colonna saldo:' : 'Balance column:';
  String get amountRequired => _it ? 'importo *' : 'amount *';
  String get concentrationRisk => _it ? 'Rischio concentrazione' : 'Concentration Risk';
  String get unclassified => _it ? 'Non classificato' : 'Unclassified';
  String get allocGeographic => _it ? 'Allocazione geografica' : 'Geographic Allocation';
  String get allocSector => _it ? 'Allocazione settoriale' : 'Sector Allocation';
  String get allocAssetClass => _it ? 'Asset class' : 'Asset Class';
  String get allocInstrument => _it ? 'Tipo strumento' : 'Instrument Type';
  String get allocCurrency => _it ? 'Esposizione valutaria' : 'Currency Exposure';
  String get allocTopHoldings => _it ? 'Principali posizioni' : 'Top Holdings';
  String get allocPortfolioVal => _it ? 'Valore portafoglio' : 'Portfolio Value';
  String get allocHoldings => _it ? 'Posizioni' : 'Holdings';
  String get allocWellDiversified => _it ? 'Ben diversificato' : 'Well diversified';
  String get allocModeratelyConcentrated => _it ? 'Moderatamente concentrato' : 'Moderately concentrated';
  String get allocHighlyConcentrated => _it ? 'Altamente concentrato' : 'Highly concentrated';

  // ── Instrument Type labels ──
  String get instrumentStock => _it ? 'Azione' : 'Stock';
  String get instrumentBond => _it ? 'Obbligazione' : 'Bond';
  String get instrumentEtf => 'ETF';
  String get instrumentEtc => 'ETC';
  String get instrumentFund => _it ? 'Fondo' : 'Fund';
  String get instrumentPension => _it ? 'Fondo pensione' : 'Pension Fund';
  String get instrumentCrypto => _it ? 'Cripto' : 'Crypto';
  String get instrumentCash => _it ? 'Liquidità' : 'Cash';
  String get instrumentDeposit => _it ? 'Deposito' : 'Deposit';
  String get instrumentRealEstate => _it ? 'Immobile' : 'Real Estate';
  String get instrumentAlternative => _it ? 'Alternativo' : 'Alternative';
  String get instrumentLiability => _it ? 'Passività' : 'Liability';

  // ── Asset Class labels ──
  String get assetClassEquity => _it ? 'Azionario' : 'Equity';
  String get assetClassFixedIncome => _it ? 'Obbligazionario' : 'Fixed Income';
  String get assetClassCommodities => _it ? 'Materie prime' : 'Commodities';
  String get assetClassMoneyMarket => _it ? 'Monetario' : 'Money Market';
  String get assetClassCash => _it ? 'Liquidità' : 'Cash';
  String get assetClassCrypto => _it ? 'Cripto' : 'Crypto';
  String get assetClassRealEstate => _it ? 'Immobiliare' : 'Real Estate';
  String get assetClassAlternative => _it ? 'Alternativi' : 'Alternative';
  String get assetClassMultiAsset => _it ? 'Misto' : 'Multi-Asset';

  // ── Concentration: weight of the largest holdings ──
  String get top1 => _it ? 'Prima posizione' : 'Top 1';
  String get top3 => _it ? 'Prime 3 posizioni' : 'Top 3';
  String get top5 => _it ? 'Prime 5 posizioni' : 'Top 5';

  String instrumentTypeLabel(InstrumentType t) => switch (t) {
    InstrumentType.stock => instrumentStock,
    InstrumentType.bond => instrumentBond,
    InstrumentType.etf => instrumentEtf,
    InstrumentType.etc => instrumentEtc,
    InstrumentType.fund => instrumentFund,
    InstrumentType.pension => instrumentPension,
    InstrumentType.crypto => instrumentCrypto,
    InstrumentType.cash => instrumentCash,
    InstrumentType.deposit => instrumentDeposit,
    InstrumentType.realEstate => instrumentRealEstate,
    InstrumentType.alternative => instrumentAlternative,
    InstrumentType.liability => instrumentLiability,
  };

  String assetClassLabel(AssetClass c) => switch (c) {
    AssetClass.equity => assetClassEquity,
    AssetClass.fixedIncome => assetClassFixedIncome,
    AssetClass.commodities => assetClassCommodities,
    AssetClass.moneyMarket => assetClassMoneyMarket,
    AssetClass.cash => assetClassCash,
    AssetClass.crypto => assetClassCrypto,
    AssetClass.realEstate => assetClassRealEstate,
    AssetClass.alternative => assetClassAlternative,
    AssetClass.multiAsset => assetClassMultiAsset,
  };

  // ── ATH celebration ────────────────────────────────────────
  String get athCelebrationTitle => _it ? 'Nuovo Massimo Storico!' : 'New All-Time High!';

  // ── Intermediaries ─────────────────────────────────────────
  String get vsATH => _it ? 'vs Max' : 'vs ATH';
  String get value => _it ? 'Valore' : 'Value';
  String get intermediary => _it ? 'Intermediario' : 'Intermediary';
  String get intermediaries => _it ? 'Intermediari' : 'Intermediaries';
  String get addIntermediary => _it ? 'Aggiungi intermediario' : 'Add Intermediary';
  String get editIntermediary => _it ? 'Modifica intermediario' : 'Edit Intermediary';
  String get deleteIntermediary => _it ? 'Elimina intermediario' : 'Delete Intermediary';
  String get intermediaryName => _it ? 'Nome intermediario' : 'Intermediary Name';
  String get unassigned => _it ? 'Non assegnato' : 'Unassigned';
  String get selectIntermediary => _it ? 'Seleziona intermediario' : 'Select Intermediary';
  String get selectIntermediaryEmpty => _it ? 'Nessun intermediario. Creane uno per procedere.' : 'No intermediary yet. Create one to continue.';
  String get close => _it ? 'Chiudi' : 'Close';
  String get fullscreen => _it ? 'Schermo intero' : 'Full screen';
  String get chartMaShort => _it ? 'MM:' : 'MA:';

  // ── Multi-select ─────────────────────────────────────────
  String nSelected(int n) => _it ? (n == 1 ? '1 selezionato' : '$n selezionati') : '$n selected';
  String get selectAll => _it ? 'Seleziona tutto' : 'Select all';
  String get deselectAll => _it ? 'Deseleziona tutto' : 'Deselect all';
  String get bulkDeleteTitle => _it ? 'Eliminare gli elementi?' : 'Delete items?';
  String bulkDeleteBody(int n) => _it
      ? (n == 1 ? 'Verrà eliminato 1 elemento. Operazione irreversibile.' : 'Verranno eliminati $n elementi. Operazione irreversibile.')
      : (n == 1 ? '1 item will be permanently deleted. This cannot be undone.' : '$n items will be permanently deleted. This cannot be undone.');

  // ── DB Picker ────────────────────────────────────────────

  // ── Main / App Shell ────────────────────────────────────
  String get noNetworkRetry => _it ? 'Nessuna rete - tocca per riprovare' : 'No network - tap to retry';

  // ── Bug Reporter / Ticketer ────────────────────────────
  String get support => _it ? 'Supporto' : 'Support';
  String get ticketerConfirmDesc => _it
      ? 'Questa operazione:\n• Nasconderà gli importi\n• Catturerà uno screenshot\n• Raccoglierà i log della sessione\n• Aprirà una segnalazione GitHub nel browser'
      : 'This will:\n• Hide amounts\n• Take a screenshot\n• Collect session logs\n• Open a GitHub issue in your browser';
  String get ticketerLoginReminder => _it
      ? 'Assicurati di aver effettuato l\'accesso a GitHub nel tuo browser predefinito.'
      : 'Make sure you are logged into GitHub in your default browser.';
  String get ticketerContinue => _it ? 'Continua' : 'Continue';
  String get ticketerClose => _it ? 'Chiudi' : 'Close';
  String get ticketerOpenIssue => _it ? 'Apri segnalazione GitHub' : 'Open GitHub Issue';
  String get ticketerFilesSaved => _it ? 'File salvati sul Desktop:' : 'Files saved to Desktop:';
  String get ticketerUploadReminder =>
      _it ? 'Apri la cartella, poi trascina i file nella segnalazione GitHub.' : 'Open the folder, then drag the files into the GitHub issue.';
  String get ticketerRevealFile => _it ? 'Apri cartella' : 'Show in Finder';
  String get ticketerTapToPreview => _it ? 'Tocca per ingrandire e verificare' : 'Tap to enlarge and verify';
  String get ticketerScreenshotBanner =>
      _it ? 'Questo screenshot deve essere caricato nella segnalazione GitHub' : 'This screenshot must be uploaded to the GitHub issue';
  String get ticketerDescriptionLabel => _it ? 'Descrizione del problema' : 'Describe the issue';
  String get ticketerStepsLabel => _it ? 'Passaggi per riprodurre' : 'Steps to reproduce';
  String get ticketerStepsHint => _it ? '1. Apri...\n2. Clicca...' : '1. Open...\n2. Click...';

  // ── Transaction categorization ─────────────────────────
  String get category => _it ? 'Categoria' : 'Category';
  String get categories => _it ? 'Categorie' : 'Categories';
  String get uncategorized => _it ? 'Senza categoria' : 'Uncategorized';
  String uncategorizedCount(int n) => _it ? 'Senza categoria ($n)' : 'Uncategorized ($n)';
  String get noCategory => _it ? 'Nessuna categoria' : 'No category';
  String get categoriesAndRules => _it ? 'Categorie e regole' : 'Categories & rules';
  String get rules => _it ? 'Regole' : 'Rules';
  String get newRule => _it ? 'Nuova regola' : 'New rule';
  String get editRule => _it ? 'Modifica regola' : 'Edit rule';
  String get newCategory => _it ? 'Nuova categoria' : 'New category';
  String get newCategoryEllipsis => _it ? 'Nuova categoria…' : 'New category…';
  String createCategoryNamed(String name) => _it ? 'Crea "$name"' : 'Create "$name"';
  String get editCategory => _it ? 'Modifica categoria' : 'Edit category';
  String get categoryName => _it ? 'Nome categoria' : 'Category name';
  String get categoryTypeLabel => _it ? 'Tipo' : 'Type';
  String get archived => _it ? 'Archiviata' : 'Archived';
  String get showArchived => _it ? 'Mostra archiviate' : 'Show archived';
  String get restoreDefaultCategories => _it ? 'Ripristina categorie predefinite' : 'Restore default categories';
  String restoredCategories(int n) =>
      _it ? (n == 1 ? 'Categoria ripristinata: 1' : 'Categorie ripristinate: $n') : (n == 1 ? 'Restored 1 category' : 'Restored $n categories');
  String get deleteCategoryTitle => _it ? 'Eliminare la categoria?' : 'Delete category?';
  String deleteCategoryBody(int tx, int rules) => _it
      ? 'Usata da ${tx == 1 ? '1 transazione' : '$tx transazioni'} e ${rules == 1 ? '1 regola' : '$rules regole'}. Scegli dove spostarle, oppure lasciale senza categoria (le regole verranno eliminate).'
      : 'Used by ${tx == 1 ? '1 transaction' : '$tx transactions'} and ${rules == 1 ? '1 rule' : '$rules rules'}. Pick where to move them, or leave them uncategorized (rules will be deleted).';
  String get reassignTo => _it ? 'Sposta in' : 'Move to';
  String get leaveUncategorized => _it ? 'Lascia senza categoria' : 'Leave uncategorized';
  String get essentialExpense => _it ? 'Spesa essenziale' : 'Essential expense';
  String categoryTypeName(CategoryType t) => switch (t) {
    CategoryType.income => _it ? 'Entrata' : 'Income',
    CategoryType.expense => _it ? 'Spesa' : 'Expense',
    CategoryType.transfer => _it ? 'Trasferimento' : 'Transfer',
    CategoryType.reimbursement => _it ? 'Rimborso' : 'Reimbursement',
  };

  /// Display name for a seeded category key. Falls back to the key itself
  /// for unknown keys so a stale DB never renders an empty label.
  String categoryNameFor(String key) => switch (key) {
    'salary' => _it ? 'Stipendio' : 'Salary',
    'interestDividends' => _it ? 'Interessi e dividendi' : 'Interest & dividends',
    'otherIncome' => _it ? 'Altre entrate' : 'Other income',
    'refunds' => _it ? 'Rimborsi' : 'Refunds',
    'transfer' => _it ? 'Trasferimenti' : 'Transfers',
    'investments' => _it ? 'Investimenti' : 'Investments',
    'groceries' => _it ? 'Spesa alimentare' : 'Groceries',
    'restaurantsBars' => _it ? 'Ristoranti e bar' : 'Restaurants & bars',
    'transport' => _it ? 'Trasporti' : 'Transport',
    'carFuelTolls' => _it ? 'Auto, carburante e pedaggi' : 'Car, fuel & tolls',
    'housing' => _it ? 'Casa' : 'Housing',
    'utilities' => _it ? 'Utenze' : 'Utilities',
    'health' => _it ? 'Salute' : 'Health',
    'insurance' => _it ? 'Assicurazioni' : 'Insurance',
    'shopping' => _it ? 'Shopping' : 'Shopping',
    'subscriptionsEntertainment' => _it ? 'Abbonamenti e svago' : 'Subscriptions & entertainment',
    'travel' => _it ? 'Viaggi' : 'Travel',
    'education' => _it ? 'Istruzione' : 'Education',
    'childcare' => _it ? 'Figli e asilo' : 'Childcare',
    'giftsDonations' => _it ? 'Regali e donazioni' : 'Gifts & donations',
    'taxesFees' => _it ? 'Tasse e imposte' : 'Taxes & fees',
    'bankFees' => _it ? 'Commissioni bancarie' : 'Bank fees',
    'cash' => _it ? 'Contanti' : 'Cash',
    'other' => _it ? 'Altro' : 'Other',
    _ => key,
  };

  String entryKindName(BankEntryKind k) => switch (k) {
    BankEntryKind.cardPayment => _it ? 'Pagamento con carta' : 'Card payment',
    BankEntryKind.cardTopUp => _it ? 'Ricarica carta' : 'Card top-up',
    BankEntryKind.transfer => _it ? 'Bonifico' : 'Transfer',
    BankEntryKind.directDebit => _it ? 'Addebito diretto' : 'Direct debit',
    BankEntryKind.standingOrder => _it ? 'Ordine permanente' : 'Standing order',
    BankEntryKind.atmWithdrawal => _it ? 'Prelievo' : 'ATM withdrawal',
    BankEntryKind.cashDeposit => _it ? 'Versamento contanti' : 'Cash deposit',
    BankEntryKind.fee => _it ? 'Commissione' : 'Fee',
    BankEntryKind.salary => _it ? 'Stipendio' : 'Salary',
    BankEntryKind.securitiesTrade => _it ? 'Compravendita titoli' : 'Securities trade',
    BankEntryKind.interest => _it ? 'Interessi' : 'Interest',
    BankEntryKind.refund => _it ? 'Rimborso' : 'Refund',
    BankEntryKind.fxExchange => _it ? 'Cambio valuta' : 'FX exchange',
    BankEntryKind.tax => _it ? 'Imposta' : 'Tax',
    BankEntryKind.unknown => _it ? 'Sconosciuto' : 'Unknown',
  };

  String ruleMatchTypeName(RuleMatchType t) => switch (t) {
    RuleMatchType.merchantKey => _it ? 'Controparte' : 'Merchant',
    RuleMatchType.contains => _it ? 'Descrizione contiene' : 'Description contains',
    RuleMatchType.regex => _it ? 'Espressione regolare' : 'Regular expression',
    RuleMatchType.entryKind => _it ? 'Tipo di movimento' : 'Entry type',
  };
  String ruleDirectionName(RuleDirection d) => switch (d) {
    RuleDirection.any => _it ? 'Entrate e uscite' : 'Inflows & outflows',
    RuleDirection.inflow => _it ? 'Solo entrate' : 'Inflows only',
    RuleDirection.outflow => _it ? 'Solo uscite' : 'Outflows only',
  };
  String get rulePattern => _it ? 'Valore' : 'Pattern';
  String get ruleMatchType => _it ? 'Criterio' : 'Match';
  String get ruleAccountScope => _it ? 'Conto' : 'Account';
  String get ruleDirection => _it ? 'Direzione' : 'Direction';
  String get amountMin => _it ? 'Importo minimo' : 'Min amount';
  String get amountMax => _it ? 'Importo massimo' : 'Max amount';
  String get ruleActive => _it ? 'Attiva' : 'Active';
  String get invalidPattern => _it ? 'Valore non valido' : 'Invalid pattern';
  String ruleMatchesPreview(int total, int uncategorized) => _it
      ? (total == 1
            ? 'Corrisponde a 1 transazione ($uncategorized senza categoria)'
            : 'Corrisponde a $total transazioni ($uncategorized senza categoria)')
      : (total == 1 ? 'Matches 1 transaction ($uncategorized uncategorized)' : 'Matches $total transactions ($uncategorized uncategorized)');
  String get noRulesYet => _it
      ? 'Nessuna regola. Usa la procedura guidata o aggiungi una regola per iniziare a classificare.'
      : 'No rules yet. Use the wizard or add a rule to start classifying.';
  String get noCategoriesYet => _it ? 'Nessuna categoria.' : 'No categories.';
  String get rulesChangedBanner =>
      _it ? 'Le regole sono cambiate: riesegui la classificazione per applicarle.' : 'Rules changed — run the classifier to apply them.';
  String get classifyUncategorized => _it ? 'Applica le regole ai senza categoria' : 'Apply rules to uncategorized';
  String get reclassifyEverything => _it ? 'Riapplica le regole a tutto' : 'Re-apply rules to everything';
  String get reclassifyEverythingTitle => _it ? 'Riapplicare le regole a tutto?' : 'Re-apply rules to everything?';
  String get reclassifyEverythingBody => _it
      ? 'Le regole sovrascriveranno la categoria di tutte le transazioni a cui corrispondono, anche quelle già classificate.'
      : 'Rules will overwrite the category of every transaction they match, including already-categorized ones.';
  String categorizedWithoutRuleIntro(int n) => _it
      ? '${n == 1 ? '1 transazione non corrisponde' : '$n transazioni non corrispondono'} a nessuna regola: la categoria è stata messa a mano, oppure veniva da una regola poi cancellata, modificata o disattivata. Spunta quelle da tenere: le altre restano senza categoria.'
      : '${n == 1 ? '1 transaction matches' : '$n transactions match'} no rule: the category was set by hand, or came from a rule since deleted, changed or turned off. Tick the ones to keep: the others become uncategorized.';
  String get keepAllCategories => _it ? 'Tienile tutte' : 'Keep them all';
  String classifyResultSnack(int changed, int left) => _it
      ? (changed == 1 ? 'Classificata 1 transazione, $left senza categoria' : 'Classificate $changed transazioni, $left senza categoria')
      : (changed == 1 ? 'Classified 1 transaction, $left uncategorized' : 'Classified $changed transactions, $left uncategorized');
  String reclassifyResultSnack(int classified, int cleared, int left) => _it
      ? '${classified == 1 ? 'Classificata 1 transazione' : 'Classificate $classified transazioni'}, categoria tolta a $cleared, $left senza categoria'
      : 'Classified ${classified == 1 ? '1 transaction' : '$classified transactions'}, category removed from $cleared, $left uncategorized';
  String get searchRulesHint =>
      _it ? 'Cerca per valore, categoria, conto o tipo di movimento' : 'Search by pattern, category, account or entry type';
  String rulesSortedBy(String by) => _it ? 'Ordinate per: $by' : 'Sorted by: $by';
  String get ruleSortApplication => _it ? 'Ordine di applicazione' : 'Order of application';
  String get ruleSortPattern => _it ? 'Valore (A-Z)' : 'Pattern (A-Z)';
  String get ruleSortCategory => _it ? 'Categoria' : 'Category';
  String get ruleSortCoverage => _it ? 'Transazioni coperte (prima le meno)' : 'Transactions covered (fewest first)';
  String get rulePositionTooltip => _it ? 'Posizione nell\'ordine di applicazione' : 'Position in the order of application';
  String get ruleCoverageTooltip => _it
      ? 'Transazioni che questa regola classificherebbe adesso: per ognuna decide la prima regola che corrisponde'
      : 'Transactions this rule would classify now: for each one, the first matching rule decides';
  String get setCategory => _it ? 'Imposta categoria' : 'Set category';
  String setCategoryCount(int n) => _it
      ? (n == 1 ? 'Categoria impostata su 1 transazione' : 'Categoria impostata su $n transazioni')
      : (n == 1 ? 'Category set on 1 transaction' : 'Category set on $n transactions');
  String get merchant => _it ? 'Controparte' : 'Merchant';
  String get entryType => _it ? 'Tipo di movimento' : 'Entry type';
  String get categoryFilterTitle => _it ? 'Categorie' : 'Categories';

  // ── Rules export / import ──
  String get rulesTransfer => _it ? 'Esporta o importa regole' : 'Export or import rules';
  String get exportRules => _it ? 'Esporta regole e categorie…' : 'Export rules & categories…';
  String get importRules => _it ? 'Importa regole e categorie…' : 'Import rules & categories…';
  String get exportRulesPickerTitle => _it ? 'Esporta regole' : 'Export rules';
  String get importRulesPickerTitle => _it ? 'Importa regole' : 'Import rules';
  String _ruleCount(int n) => _it ? (n == 1 ? '1 regola' : '$n regole') : (n == 1 ? '1 rule' : '$n rules');
  String _categoryCount(int n) => _it ? (n == 1 ? '1 categoria' : '$n categorie') : (n == 1 ? '1 category' : '$n categories');
  String rulesExported(int rules, int categories) =>
      _it ? 'Esportate ${_ruleCount(rules)} e ${_categoryCount(categories)}' : 'Exported ${_ruleCount(rules)} and ${_categoryCount(categories)}';
  String get rulesExportFailed => _it ? 'Esportazione delle regole non riuscita' : 'Rules export failed';
  String get rulesImportFailed => _it ? 'Importazione delle regole non riuscita' : 'Rules import failed';
  String get importRulesConfirmTitle => _it ? 'Importare le regole?' : 'Import rules?';
  String importRulesConfirmBody(int fileRules, int fileCategories, int currentRules) {
    final head = _it
        ? 'Il file contiene ${_ruleCount(fileRules)} e ${_categoryCount(fileCategories)}.'
        : 'The file holds ${_ruleCount(fileRules)} and ${_categoryCount(fileCategories)}.';
    final replaced = currentRules == 0
        ? ''
        : _it
        ? (currentRules == 1 ? ' La tua regola attuale verrà sostituita.' : ' Le tue $currentRules regole attuali verranno sostituite.')
        : (currentRules == 1 ? ' Your current rule will be replaced.' : ' Your $currentRules current rules will be replaced.');
    final categories = _it
        ? ' Le categorie del file vengono aggiunte o aggiornate; le altre tue categorie restano come sono.'
        : ' Categories in the file are added or updated; your other categories stay as they are.';
    return '$head$replaced$categories';
  }

  String get importRulesConfirm => _it ? 'Importa' : 'Import';
  String get importRulesReplace => _it ? 'Sostituisci le regole' : 'Replace rules';
  String rulesImported(int rules, int categoriesAdded, {int skipped = 0, List<String> missingAccounts = const []}) {
    final imported = _it ? (rules == 1 ? 'Importata 1 regola' : 'Importate $rules regole') : 'Imported ${_ruleCount(rules)}';
    final added = categoriesAdded == 0
        ? ''
        : _it
        ? (categoriesAdded == 1 ? ', aggiunta 1 categoria' : ', aggiunte $categoriesAdded categorie')
        : ', added ${_categoryCount(categoriesAdded)}';
    final left = skipped == 0
        ? ''
        : _it
        ? '. ${skipped == 1 ? '1 regola saltata' : '$skipped regole saltate'}: ${missingAccounts.length == 1 ? 'conto non trovato' : 'conti non trovati'} (${missingAccounts.join(', ')})'
        : '. ${skipped == 1 ? '1 rule' : '$skipped rules'} skipped: ${missingAccounts.length == 1 ? 'account' : 'accounts'} not found (${missingAccounts.join(', ')})';
    return '$imported$added$left';
  }

  String ruleFileProblem(RuleFileProblem p) => switch (p) {
    RuleFileProblem.notRulesFile => _it ? 'Questo file non è un\'esportazione di regole' : 'This file is not a rules export',
    RuleFileProblem.newerVersion =>
      _it
          ? 'File creato da una versione più recente dell\'app: aggiorna l\'app e riprova'
          : 'This file was made by a newer version of the app: update the app and try again',
    RuleFileProblem.normalizerMismatch =>
      _it
          ? 'File esportato da un\'altra versione dell\'app: qui le sue regole sulle controparti non funzionerebbero. Esportalo di nuovo con questa versione'
          : 'This file was exported by another version of the app: its merchant rules would not match here. Export it again with this version',
    RuleFileProblem.invalidContent =>
      _it ? 'Il file delle regole è danneggiato: non è stato importato nulla' : 'The rules file is damaged: nothing was imported',
  };

  // Wizard
  String get classificationWizardTitle => _it ? 'Classifica le transazioni' : 'Classify transactions';
  String get reviewUncategorized => _it ? 'Classifica' : 'Classify';
  String reviewUncategorizedCount(int n) => _it ? 'Classifica $n senza categoria' : 'Classify $n uncategorized';
  String wizardProgress(int done, int total, int pct) => _it ? '$done di $total classificate ($pct%)' : '$done of $total classified ($pct%)';
  String wizardProgressAmount(String done, String total, String currency, int pct) =>
      _it ? '$done di $total $currency classificati ($pct%)' : '$done of $total $currency classified ($pct%)';
  String wizardProgressRows(int done, int total) => _it ? '$done di $total movimenti' : '$done of $total transactions';
  String wizardFxExcludedNote(int n) => _it
      ? (n == 1 ? '1 movimento senza tasso di cambio: escluso dagli importi' : '$n movimenti senza tasso di cambio: esclusi dagli importi')
      : (n == 1
            ? '1 entry without an exchange rate: excluded from the amounts'
            : '$n entries without an exchange rate: excluded from the amounts');
  String wizardGroupTotal(int n, String amounts) => _it
      ? (n == 1 ? 'Stai classificando $amounts' : 'Stai classificando $n movimenti per $amounts')
      : (n == 1 ? 'You are classifying $amounts' : 'You are classifying $n transactions worth $amounts');
  String wizardGroupFxMissing(int n) => _it ? '($n senza tasso di cambio)' : '($n without an exchange rate)';
  String wizardSimilarCount(int n) => _it
      ? (n == 1 ? '1 altra transazione simile' : '$n altre transazioni simili')
      : (n == 1 ? '1 other similar transaction' : '$n other similar transactions');
  String get wizardNoSimilar => _it ? 'Nessun\'altra transazione simile' : 'No other similar transactions';
  String get wizardAllDone => _it ? 'Tutte le transazioni sono classificate.' : 'All transactions are classified.';
  String get wizardAllDoneSubtitle =>
      _it ? 'Le regole create classificheranno anche le prossime importazioni.' : 'The rules you created will also classify future imports.';
  String get wizardNothingLeftInScope => _it
      ? 'Hai saltato tutte le transazioni rimaste. Ricomincia per rivederle.'
      : 'You skipped every remaining transaction. Restart to review them.';
  String get wizardRestart => _it ? 'Ricomincia' : 'Restart';
  String get wizardSkip => _it ? 'Salta' : 'Skip';
  String get wizardUndo => _it ? 'Annulla ultima' : 'Undo last';
  String get wizardApply => _it ? 'Applica' : 'Apply';
  String get removeCategory => _it ? 'Rimuovi categoria' : 'Remove category';
  String get categoryRemovedSnack => _it ? 'Categoria rimossa' : 'Category removed';
  String get wizardPickCategory => _it ? 'Scegli una categoria' : 'Pick a category';
  String get wizardRuleScope => _it ? 'Applica a' : 'Apply to';
  String get wizardScopeMerchant => _it ? 'Questa controparte' : 'This merchant';
  String get wizardScopeContains => _it ? 'Descrizione contiene…' : 'Description contains…';
  String get wizardScopeEntryKind => _it ? 'Questo tipo di movimento' : 'This entry type';
  String get wizardScopeOnlyThis => _it ? 'Solo questa transazione' : 'Only this transaction';
  String get wizardScopeAllAccounts => _it ? 'Tutti i conti' : 'All accounts';
  String get wizardScopeThisAccount => _it ? 'Solo questo conto' : 'This account only';
  String get wizardRecentCategories => _it ? 'Recenti' : 'Recent';
  String get wizardSamples => _it ? 'Esempi' : 'Samples';
  String wizardApplied(int n) => _it
      ? (n == 1 ? 'Regola creata: 1 transazione classificata' : 'Regola creata: $n transazioni classificate')
      : (n == 1 ? 'Rule created: 1 transaction classified' : 'Rule created: $n transactions classified');
  String get wizardUndone => _it ? 'Ultima azione annullata' : 'Last action undone';
  String get wizardAccountsLabel => _it ? 'Conti' : 'Accounts';
  String get categorizedLabel => _it ? 'Classificate' : 'Categorized';
  String wizardExcludedNote(int n) => _it
      ? '${n == 1 ? '1 movimento non partecipa' : '$n movimenti non partecipano'}: trasferimenti, storni, rettifiche e annullati'
      : '${n == 1 ? '1 entry does not take part' : '$n entries do not take part'}: transfers, no-ops, adjustments and cancelled';
  String ledgerRoleName(LedgerRole r) => switch (r) {
    LedgerRole.transfer => _it ? 'Trasferimento' : 'Transfer',
    LedgerRole.noOp => _it ? 'Storno' : 'No-op',
    LedgerRole.adjustment => _it ? 'Rettifica' : 'Adjustment',
    LedgerRole.cancelled => _it ? 'Annullato' : 'Cancelled',
    LedgerRole.refunded => _it ? 'Rimborsata' : 'Refunded',
    LedgerRole.refund => _it ? 'Rimborso di spese' : 'Refund of expenses',
  };
  String notCategorizableBecause(String role) => _it
      ? 'Non classificabile: $role. Questi movimenti sono già spiegati dal registro e non partecipano alla categorizzazione.'
      : 'Not categorizable: $role. These entries are already explained by the ledger and do not take part in categorization.';
  // A ledger row's category badge opens the row in its editor, on its
  // classification card.
  String get classifyTransaction => _it ? 'Classifica' : 'Classify';
  String get transactionNotClassifiable => _it
      ? 'Questa transazione non si può classificare: il registro la spiega già (trasferimento, storno, rettifica, rimborso o annullata).'
      : 'This transaction cannot be classified: the ledger already explains it (a transfer, no-op, adjustment, refund or cancelled row).';

  // Spending by category chart
  String get spendingByCategoryTitle => _it ? 'Dove vanno i soldi' : 'Where the money goes';
  String get spendingByCategorySubtitle => _it
      ? 'Da dove arrivano e dove vanno i soldi, per categoria, nel periodo scelto (mese in corso se non ne scegli)'
      : 'Where the money comes from and where it goes, by category, in the picked period (this month to date if none)';
  String get spendingByCategoryEmpty => _it
      ? 'Nessuna entrata o spesa da mostrare. Importa i movimenti e usa la procedura guidata per assegnare le categorie.'
      : 'No income or spending to show yet. Import transactions and use the wizard to assign categories.';
  String get sankeyRefunds => _it ? 'Rimborsi ricevuti' : 'Refunds received';

  /// A refund Income record among the refunds received: a payslip's refund
  /// is no transaction.
  String get recordedRefundRow => _it ? 'Rimborso registrato in Entrate' : 'Refund recorded in Income';
  String get sankeyUntrackedIncome => _it ? 'Entrate non tracciate' : 'Untracked income';
  String get sankeyUntrackedExpenses => _it ? 'Spese non tracciate' : 'Untracked expenses';

  /// A part of the untracked income or expenses (see [UntrackedPart]).
  String untrackedPartLabel(UntrackedPart part) => switch (part) {
    UntrackedPart.uncategorizedInflows => _it ? 'Entrate senza categoria' : 'Money in without a category',
    UntrackedPart.incomeWithoutRecord => _it ? 'Entrate senza record in Entrate' : 'Money in with no Income record',
    UntrackedPart.recordsWithoutInflow => _it ? 'Record in Entrate senza movimento' : 'Income records with no money in',
    UntrackedPart.unpairedTransfers => _it ? 'Trasferimenti senza la loro coppia' : 'Transfers without their other leg',
    UntrackedPart.investments => _it ? 'Investimenti e commissioni' : 'Investments and commissions',
    UntrackedPart.afterToday => _it ? 'Movimenti dopo oggi' : 'Movements after today',
    UntrackedPart.outsideSavings => _it ? 'Conti fuori dai risparmi' : 'Accounts outside savings',
    UntrackedPart.other => _it ? 'Il resto' : 'The rest',
  };

  /// What a part of the untracked figure is, and what makes it tracked.
  String untrackedPartHint(UntrackedPart part) => switch (part) {
    UntrackedPart.uncategorizedInflows =>
      _it ? 'Dagli una categoria, o collegali come rimborso' : 'Give them a category, or link them as a refund',
    UntrackedPart.incomeWithoutRecord =>
      _it ? 'Registrali in Entrate, o cambia categoria se sono rimborsi' : 'Record them in Income, or change the category if they are refunds',
    UntrackedPart.recordsWithoutInflow =>
      _it ? 'Soldi arrivati su un conto non importato o in contanti' : 'Money paid into an account not imported, or in cash',
    UntrackedPart.unpairedTransfers =>
      _it ? "L'altro conto non è nell'app, o i giorni sono diversi" : 'The other account is not in the app, or the days differ',
    UntrackedPart.investments =>
      _it
          ? "Quanto è uscito dai conti per investire contro quanto è entrato negli investimenti: commissioni, o acquisti pagati con un'altra categoria"
          : 'What left the accounts to invest against what went into the investments: commissions, or buys paid with another category',
    UntrackedPart.afterToday => _it ? 'Contano dal loro giorno' : 'They count from their day',
    UntrackedPart.outsideSavings => _it ? 'Conto disattivato o senza saldi' : 'An account switched off, or without balances',
    UntrackedPart.other =>
      _it ? 'Cambi, saldi iniziali, rettifiche senza un movimento' : 'Exchange rates, opening balances, adjustments without a movement',
  };

  String get sankeyFromSavings => _it ? 'Dai risparmi' : 'From savings';
  String get sankeyTotal => _it ? 'Disponibile' : 'Available';
  String get sankeyEssential => _it ? 'Essenziali' : 'Essential';
  String get sankeyDiscretionary => _it ? 'Non essenziali' : 'Discretionary';
  String get sankeySaved => _it ? 'Risparmiato' : 'Saved';
  // The month selector's first choice: no month, the year picked.
  String get sankeyWholeYear => _it ? 'Tutto l\'anno' : 'Whole year';
  String get sankeySource => _it
      ? 'Entrate, uscite e risparmi come nel grafico annuale; le categorie vengono dai movimenti'
      : 'Income, expenses and savings as in the yearly chart; categories come from the transactions';
  String sankeyTransfersExcluded(String amount) =>
      _it ? 'Trasferimenti e investimenti non conteggiati come spese: $amount' : 'Transfers and investments not counted as expenses: $amount';
  String get sankeyTapHint => _it ? 'Tocca un nodo per vedere di cosa è fatto' : 'Tap a node to see what it is made of';
  String spendingFxExcluded(int n) => _it
      ? (n == 1 ? '1 transazione esclusa: tasso di cambio non disponibile' : '$n transazioni escluse: tasso di cambio non disponibile')
      : (n == 1 ? '1 transaction excluded: exchange rate unavailable' : '$n transactions excluded: exchange rate unavailable');

  // ── Import messages ─────────────────────────────────────────
  // Why rows were not imported (ImportIssue); [line] is the file's data row.
  String get importDateAmountRequired => _it ? 'Le colonne data e importo sono obbligatorie' : 'The date and amount columns are required';
  String get importIsinRequired =>
      _it ? 'Mappa la colonna ISIN oppure importa in una singola attività' : 'Map the ISIN column, or import into a single asset';
  String importLineEmptyIsin(int line) => _it ? 'Riga $line: ISIN mancante' : 'Line $line: no ISIN';
  String importLineEmptyDate(int line) => _it ? 'Riga $line: data mancante' : 'Line $line: no date';
  String importLineInvalidDate(int line, String value) => _it ? 'Riga $line: "$value" non è una data' : 'Line $line: "$value" is not a date';
  String importLineEmptyAmount(int line) => _it ? 'Riga $line: importo mancante' : 'Line $line: no amount';
  String importLineInvalidAmount(int line, String value, String locale) =>
      _it ? 'Riga $line: "$value" non è un numero nel formato $locale' : 'Line $line: "$value" is not a number in the $locale format';
  String importLineUntaggedType(int line, String value) =>
      _it ? 'Riga $line: il tipo "$value" non è classificato' : 'Line $line: the type "$value" is not tagged';
  String importLineRejected(int line, String fields) =>
      _it ? 'Riga $line: valore non accettato per $fields' : 'Line $line: value not accepted for $fields';
  String importLineFailed(int line, String detail) => _it ? 'Riga $line: $detail' : 'Line $line: $detail';
  String importReplaceAborted(int rejected, String from, int existing) => _replaceAborted(rejected, existing, from: from);
  String importFailed(Object e) => _it ? 'Importazione non riuscita: $e' : 'Import failed: $e';
  String errorReadingFile(Object e) => _it ? 'Errore nella lettura del file: $e' : 'Error reading file: $e';
  String get balanceFilteredHelp => _it
      ? 'Solo le transazioni con valori inclusi entrano nella somma progressiva. Quelle escluse mantengono l\'ultimo saldo noto.'
      : 'Only transactions with included values contribute to the running sum. Excluded transactions still get the last known balance.';
  String get feeComputedFormula =>
      _it ? 'commissione = |importo| − quantità × prezzo / tasso di cambio' : 'fee = |amount| − quantity × price / exchange rate';
  String get balanceDiffFormula => _it ? 'importo = saldo[i] − saldo[i−1]' : 'amount = balance[i] − balance[i−1]';
  String get predictedBalanceUnknown => _it
      ? 'Sconosciuto: il movimento precedente all\'importazione non ha un saldo salvato'
      : 'Unknown: the transaction before this import has no stored balance';

  // ── App shell & shared dialogs ──────────────────────────────
  String dbOpenFailed(Object e) => _it ? 'Impossibile aprire il database: $e' : 'Failed to open database: $e';
  String get systemDefault => _it ? 'Predefinito di sistema' : 'System Default';

  /// The number/date formats the user can pick (Settings, import wizard), each
  /// named in its own language: the same labels whatever the UI language.
  List<(String, String)> get numberLocaleOptions => const [
    ('it_IT', 'Italiano (it_IT)'),
    ('en_US', 'English / US (en_US)'),
    ('en_GB', 'English / UK (en_GB)'),
    ('de_DE', 'Deutsch (de_DE)'),
    ('fr_FR', 'Français (fr_FR)'),
    ('es_ES', 'Español (es_ES)'),
  ];
  String get settingsSaveFailed => _it ? 'Impossibile salvare le impostazioni' : 'Settings could not be saved';
  String get dbExportFailed => _it ? 'Esportazione del database non riuscita' : 'Database export failed';
  String get dbImportFailed => _it ? 'Importazione del database non riuscita' : 'Database import failed';
  String get dbExportPickerTitle => _it ? 'Esporta database' : 'Export Database';
  String get dbImportPickerTitle => _it ? 'Importa database' : 'Import Database';

  /// A backup whose schema differs from the app's is refused, never merged.
  String dbSchemaMismatch(int fileVersion, int appVersion) => _it
      ? 'Questo database proviene da una versione diversa dell\'app (schema $fileVersion, questa app usa $appVersion) e non può essere caricato.'
      : 'This database comes from a different version of the app (schema $fileVersion, this app uses $appVersion) and cannot be loaded.';
  String get settingsWipeExportFailed => _it ? 'Esportazione non riuscita -- database non cancellato' : 'Export failed -- database not wiped';
  String get settingsWipeFailed => _it ? 'Impossibile cancellare il database' : 'Could not delete the database';

  /// What deleting an intermediary really does: its accounts are unlinked, and
  /// it is refused while assets still belong to it.
  String deleteIntermediaryConfirmUnlinks(String name) => _it
      ? 'Eliminare "$name"? I suoi conti verranno spostati in "Non assegnato". Un intermediario può essere eliminato solo quando nessuno strumento vi appartiene.'
      : 'Delete "$name"? Its accounts will be moved to "Unassigned". An intermediary can only be deleted once no assets belong to it.';
  String intermediaryHasAssets(String name, int n) => _it
      ? (n == 1
            ? 'Impossibile eliminare "$name": 1 strumento vi appartiene ancora. Spostalo prima su un altro intermediario.'
            : 'Impossibile eliminare "$name": $n strumenti vi appartengono ancora. Spostali prima su un altro intermediario.')
      : (n == 1
            ? 'Cannot delete "$name": 1 asset still belongs to it. Move it to another intermediary first.'
            : 'Cannot delete "$name": $n assets still belong to it. Move them to another intermediary first.');

  // ── Dashboard & health ──────────────────────────────────────
  // Health KPI formulas: the symbolic first line of each KPI's info dialog.
  String get kpiFormulaLiquidityRatio => _it ? 'Liquidità / Patrimonio netto x 100' : 'Cash / Net Worth x 100';
  String get kpiFormulaExpenseCoverage => _it ? 'Liquidità / Spese mensili' : 'Cash / Monthly Expenses';
  String get kpiFormulaSavingsRate => _it ? 'Risparmi / Entrate x 100' : 'Savings / Income x 100';
  String get kpiFormulaInvestmentWeight => _it ? 'Investimenti / Patrimonio lordo x 100' : 'Investments / Gross Assets x 100';
  String get kpiFormulaLiquidAssetRatio => _it
      ? '(Conti in positivo + Investimenti liquidi) / Patrimonio lordo x 100'
      : '(Accounts above zero + Liquid Investments) / Gross Assets x 100';
  String get kpiFormulaIncomeToWealth => _it ? 'Entrate (12 mesi) / Patrimonio netto x 100' : 'Income (12m) / Net Worth x 100';
  String get kpiFormulaDebtToAssets => _it ? 'Debiti / Patrimonio lordo x 100' : 'Owed / Gross Assets x 100';
  String get kpiFormulaCreditLineUsage => _it ? 'Conti scoperti / Fidi x 100' : 'Overdrawn Accounts / Credit Lines x 100';
  String get kpiFormulaAnnualizedReturn => _it ? 'Rendimento ponderato nel tempo, all\'anno' : 'Time-weighted return, per year';
  String get kpiFormulaLargestPosition =>
      _it ? 'Maggiore azione o cripto / Valore del portafoglio x 100' : 'Largest Stock or Crypto / Portfolio value x 100';
  String get kpiUnitMonths => _it ? ' mesi' : ' months';

  // The figures behind a Health formula, named as the app names them. The
  // amounts are position size: they sit below the symbolic first line, which
  // privacy mode blurs as one block.
  String healthDefCash(String accounts, String moneyMarket) =>
      _it ? 'Liquidità = Conti + Monetario: $accounts + $moneyMarket' : 'Cash = Accounts + Money Market: $accounts + $moneyMarket';
  String get healthDefNetWorth => _it ? 'Patrimonio netto = grafico Total Assets' : 'Net Worth = Total Assets chart';
  String healthDefGrossAssets(String netWorth, String owed) =>
      _it ? 'Patrimonio lordo = Patrimonio netto + Debiti: $netWorth + $owed' : 'Gross Assets = Net Worth + Owed: $netWorth + $owed';
  String healthDefOwed(String accounts, String liabilities) => _it
      ? 'Debiti = Conti scoperti + Passività: $accounts + $liabilities'
      : 'Owed = overdrawn Accounts + Liabilities: $accounts + $liabilities';
  String healthDefMonthlyExpenses(String annual) =>
      _it ? 'Spese mensili = spese annue stimate / 12: $annual / 12' : 'Monthly Expenses = estimated annual expenses / 12: $annual / 12';
  String get healthDefMonthlyExpensesThisYear => _it
      ? 'Spese mensili = media di quest\'anno (ancora nessun anno precedente)'
      : 'Monthly Expenses = this year\'s average (no previous year yet)';
  String healthCreditLinesNote(String unused, int months) => _it
      ? 'Fidi non usati: $unused (circa $months mesi in più, non conteggiati)'
      : 'Unused Credit Lines: $unused (about $months more months, not counted)';
  String kpiLargestPositionLine(String position, String value, String total) => '$position: $value / $total x 100';
  String get kpiNoSinglePositions => _it ? 'Nessuna azione o cripto in portafoglio' : 'No single stock or crypto held';
  String kpiReturnSince(String date, String pct) => _it ? 'Dal $date: $pct' : 'Since $date: $pct';
  String kpiReturnPerYear(String pct) => _it ? 'All\'anno: $pct' : 'Per year: $pct';
  // Health KPI descriptions, one member per rating.
  String get kpiLiquidityDescOttimo =>
      _it ? 'Ottima liquidità! Hai un buon cuscinetto per le emergenze.' : 'Excellent liquidity! You have a good emergency cushion.';
  String get kpiLiquidityDescBuono => _it ? 'Buona liquidità, sei in una posizione solida.' : 'Good liquidity, you are in a solid position.';
  String get kpiLiquidityDescSufficiente => _it
      ? 'La tua liquidità è sufficiente, ma fai attenzione a spese impreviste.'
      : 'Liquidity is fair, but watch out for unexpected expenses.';
  String get kpiLiquidityDescScarso =>
      _it ? 'Liquidità bassa. Valuta di aumentare le riserve di emergenza.' : 'Low liquidity. Consider building up emergency reserves.';
  String get kpiSavingsDescOttimo => _it
      ? 'Sei in un\'ottima situazione! Puoi dedicarti ad altri aspetti della tua vita finanziaria.'
      : 'Excellent! You can focus on other aspects of your financial life.';
  String get kpiSavingsDescBuono => _it ? 'Buon tasso di risparmio, continua così!' : 'Good savings rate, keep it up!';
  String get kpiSavingsDescSufficiente =>
      _it ? 'Tasso di risparmio nella media, cerca di migliorarlo.' : 'Average savings rate, try to improve it.';
  String get kpiSavingsDescScarso =>
      _it ? 'Tasso di risparmio basso. Cerca di ridurre le spese non essenziali.' : 'Low savings rate. Try reducing non-essential expenses.';
  String get kpiInvestWeightDescOttimo =>
      _it ? 'Gran parte di ciò che possiedi è investito sui mercati finanziari.' : 'Most of what you own is invested in the financial markets.';
  String get kpiInvestWeightDescBuono => _it
      ? 'Una buona parte di ciò che possiedi è investita: potresti metterne al lavoro di più.'
      : 'A good part of what you own is invested: you could put more of it to work.';
  String get kpiInvestWeightDescSufficiente => _it
      ? 'Solo una parte di ciò che possiedi è investita: il denaro fermo perde valore con l\'inflazione.'
      : 'Only part of what you own is invested: idle money loses value to inflation.';
  String get kpiInvestWeightDescScarso => _it
      ? 'Quasi nulla di ciò che possiedi è investito: valuta di mettere al lavoro i tuoi risparmi.'
      : 'Almost nothing of what you own is invested: consider putting your savings to work.';
  String get kpiLiquidAssetDescGood => _it
      ? 'Gran parte del tuo patrimonio è liquidabile in breve tempo: le spese impreviste non sono un problema.'
      : 'Most of your wealth is quickly convertible to cash: unexpected expenses are manageable.';
  String get kpiLiquidAssetDescLow => _it
      ? 'Una parte significativa del tuo patrimonio non è facilmente liquidabile.'
      : 'A significant portion of your wealth is not easily convertible to cash.';
  String get kpiIncomeWealthDescGood =>
      _it ? 'Le tue entrate sono proporzionate al tuo patrimonio.' : 'Your income is proportional to your wealth.';
  String get kpiIncomeWealthDescLow => _it
      ? 'Le tue entrate sono troppo basse rispetto al tuo patrimonio. Fai attenzione ai tuoi investimenti.'
      : 'Your income is too low relative to your wealth. Pay attention to your investments.';
  String get kpiFireDescOttimo =>
      _it ? 'Il tuo patrimonio investibile copre completamente il numero FIRE.' : 'Your investable net worth fully covers the FIRE number.';
  String get kpiFireDescBuono => _it
      ? 'Il tuo patrimonio investibile copre una buona parte del numero FIRE.'
      : 'Your investable net worth covers a good portion of the FIRE number.';
  String get kpiFireDescSufficiente => _it
      ? 'Il tuo patrimonio investibile copre solo in parte il numero FIRE.'
      : 'Your investable net worth covers only part of the FIRE number.';
  String get kpiFireDescScarso =>
      _it ? 'Il tuo patrimonio investibile è ancora lontano dal numero FIRE.' : 'Your investable net worth is still far from the FIRE number.';
  String get kpiDebtDescOttimo =>
      _it ? 'I debiti sono una parte trascurabile di ciò che possiedi.' : 'Debt is a negligible part of what you own.';
  String get kpiDebtDescBuono => _it ? 'I debiti sono una parte gestibile di ciò che possiedi.' : 'Debt is a manageable part of what you own.';
  String get kpiDebtDescSufficiente =>
      _it ? 'Una parte consistente di ciò che possiedi è finanziata a debito.' : 'A large part of what you own is financed by debt.';
  String get kpiDebtDescScarso =>
      _it ? 'I debiti pesano molto su ciò che possiedi. Valuta di ridurli.' : 'Debt weighs heavily on what you own. Consider paying it down.';
  String get kpiNoCreditLines => _it ? 'Non hai fidi: niente da misurare.' : 'You have no credit lines: nothing to measure.';
  String get kpiCreditUsageDescOttimo => _it ? 'Usi solo una piccola parte dei tuoi fidi.' : 'You use only a small part of your credit lines.';
  String get kpiCreditUsageDescBuono => _it ? 'Usi una parte moderata dei tuoi fidi.' : 'You use a moderate part of your credit lines.';
  String get kpiCreditUsageDescSufficiente =>
      _it ? 'Usi gran parte dei tuoi fidi: resta poco margine.' : 'You use a large part of your credit lines: little room is left.';
  String get kpiCreditUsageDescScarso => _it ? 'I tuoi fidi sono quasi esauriti.' : 'Your credit lines are almost used up.';
  String get kpiAnnualizedReturnNeedsYear => _it
      ? 'Servono almeno un anno di storico degli investimenti per annualizzare il rendimento.'
      : 'At least a year of investing history is needed to annualize the return.';
  String get kpiReturnDescOttimo =>
      _it ? 'I tuoi investimenti crescono a un ritmo annuo molto buono.' : 'Your investments grow at a strong yearly rate.';
  String get kpiReturnDescBuono =>
      _it ? 'I tuoi investimenti crescono a un buon ritmo annuo.' : 'Your investments grow at a healthy yearly rate.';
  String get kpiReturnDescSufficiente => _it
      ? 'I tuoi investimenti crescono lentamente: poco sopra l\'inflazione o meno.'
      : 'Your investments grow slowly: about as fast as inflation or less.';
  String get kpiReturnDescScarso =>
      _it ? 'I tuoi investimenti hanno perso valore nel periodo.' : 'Your investments have lost value over the period.';
  String get kpiPositionDescOttimo =>
      _it ? 'Nessuna singola azione o cripto pesa molto sul tuo portafoglio.' : 'No single stock or crypto weighs much in your portfolio.';
  String get kpiPositionDescBuono => _it
      ? 'La tua azione o cripto maggiore è una parte moderata del portafoglio.'
      : 'Your largest single stock or crypto is a moderate part of your portfolio.';
  String get kpiPositionDescSufficiente =>
      _it ? 'Un\'azione o cripto è una parte consistente del tuo portafoglio.' : 'One stock or crypto is a large part of your portfolio.';
  String get kpiPositionDescScarso => _it ? 'Un\'azione o cripto domina il tuo portafoglio.' : 'One stock or crypto dominates your portfolio.';

  /// Months of current-year data behind the FIRE expense projection.
  String fireProjectionMonths(int n) => _it ? (n == 1 ? '(1 mese)' : '($n mesi)') : '(${n}m)';
  String get hhiLabel => 'HHI';
  String terUnknownExcluded(int n) => _it
      ? (n == 1 ? '1 fondo senza TER escluso dalla media' : '$n fondi senza TER esclusi dalla media')
      : (n == 1 ? '1 fund without a TER excluded from the average' : '$n funds without a TER excluded from the average');
  // End-of-year projection (Savings Rate KPI dialog).
  String eoyTitle(int year) => _it ? 'Previsione fine anno $year' : 'End-of-year $year prediction';
  String eoyBasis(int prevYear) =>
      _it ? 'Basata sull\'andamento del $prevYear come riferimento stagionale.' : 'Based on $prevYear as the seasonal reference.';
  String get eoyHowCalculated => _it ? 'Dettagli del calcolo:' : 'How it\'s calculated:';
  String eoyPrevFullYear(int prevYear, String amount) =>
      _it ? 'Nel $prevYear, il totale annuo è stato $amount.' : 'In $prevYear, the full-year total was $amount.';
  String eoyPrevSamePeriod(String months, int prevYear, String amount) =>
      _it ? 'Nello stesso periodo ($months) del $prevYear: $amount.' : 'Over the same period ($months) in $prevYear: $amount.';
  String eoyCurrentSoFar(int year, String months, String amount, String pct, int prevYear) =>
      _it ? 'Nel $year ($months) finora: $amount ($pct rispetto al $prevYear).' : 'In $year ($months) so far: $amount ($pct vs $prevYear).';
  String eoyProjection(String formula) => _it ? 'Proiezione: $formula' : 'Projection: $formula';
  // Cash Flow charts: moving average (MA), its difference, velocities.
  String get cfMovingAverage => _it ? 'MM' : 'MA';
  String cfVsMovingAverage(String series) => _it ? '$series vs MM' : '$series vs MA';
  String cfVsMovingAverageAnd(String series, String other) => _it ? '$series vs MM e $other' : '$series vs MA & $other';
  String cfOfMovingAverage(String title) => _it ? '$title (MM)' : '$title (MA)';
  String get cfDiff => _it ? 'Diff.' : 'Diff';
  String cfVelocityOf(String series) => '$series vel.';
  // Cash Flow tab: the period bar every section follows, and its sections.
  String get cfAllYears => _it ? 'Tutti gli anni' : 'All years';
  // Cash Flow summary: the comparison with another period.
  String get cfCompare => _it ? 'Confronta' : 'Compare';
  String get cfCompareNone => _it ? 'Nessun confronto' : 'No comparison';
  String get cfComparePrevious => _it ? 'Periodo precedente' : 'Previous period';
  String get cfCompareYearEarlier => _it ? 'Stesso periodo, anno prima' : 'Same period last year';
  String cfComparedWith(String period) => _it ? 'Rispetto a $period' : 'Compared with $period';
  // A month still in progress, set against the same share of another month.
  String cfPartialMonth(String month, int days, int of, String other) => _it
      ? '$month finora: $days giorni su $of, rispetto alla stessa quota di $other'
      : '$month so far: $days of $of days, against the same share of $other';
  String cfIncomeOver(int months, int of) => _it ? 'Entrate confrontate su $months mesi di $of' : 'Income compared over $months of $of months';
  String get cfNoIncomeToCompare => _it ? 'Nessuna entrata da confrontare' : 'No income to compare';
  String cfSoFarAgainst(String period, int days, int of, String other) =>
      _it ? '$period finora ($days giorni su $of), rispetto a $other' : '$period so far ($days of $of days), against $other';
  // Cash Flow: the span selector and its custom period.
  String get cfSpanWeek => _it ? '1 s' : '1W';
  String get cfSpanMonth => _it ? '1 m' : '1M';
  String get cfSpanHalf => _it ? '6 m' : '6M';
  String get cfSpanYear => _it ? '1 a' : '1Y';
  String get cfCustomPeriod => _it ? 'Periodo personalizzato' : 'Custom period';
  String get cfByMerchant => _it ? 'Per esercente' : 'By merchant';
  String get cfNoIncome => _it ? 'Nessuna entrata nel periodo' : 'No income in this period';
  String cfRecords(int n) => _it ? (n == 1 ? '1 registrazione' : '$n registrazioni') : (n == 1 ? '1 record' : '$n records');
  String get cfSankeyNeedsMonths => _it
      ? 'Dove vanno i soldi si vede per mesi e anni: scegli 1 m o più.'
      : 'Where the money goes is shown for months and years: pick 1M or more.';
  String get cfPreviousPeriodTooltip => _it ? 'Periodo precedente' : 'Previous period';
  String get cfNextPeriodTooltip => _it ? 'Periodo successivo' : 'Next period';
  // Cash Flow → Spending: the period's ledger spending, by category and merchant.
  String cfTransactions(int n) => _it ? (n == 1 ? '1 transazione' : '$n transazioni') : (n == 1 ? '1 transaction' : '$n transactions');

  /// [n] transactions and [steps] steps of saving plans, which are no
  /// transactions.
  String cfTransactionsAndSteps(int n, int steps) => steps == 0
      ? cfTransactions(n)
      : '${cfTransactions(n)} · ${_it ? (steps == 1 ? '1 quota dei piani' : '$steps quote dei piani') : (steps == 1 ? '1 saving-plan step' : '$steps saving-plan steps')}';
  String get cfByCategory => _it ? 'Per categoria' : 'By category';
  // The period in progress, by what it is to the user.
  String get cfThisWeek => _it ? 'Questa settimana' : 'This week';
  String get cfThisMonth => _it ? 'Questo mese' : 'This month';
  String get cfThisYear => _it ? "Quest'anno" : 'This year';
  String get cfByAccount => _it ? 'Per conto' : 'By account';
  String get cfByCurrency => _it ? 'Per valuta' : 'By currency';
  // The order of the Expenses list.
  String cfSortedBy(String by) => _it ? 'Ordina per: $by' : 'Sort by: $by';
  String get cfSortTotal => _it ? 'Totale' : 'Total';
  String get cfSortChange => _it ? 'Variazione' : 'Change';
  String get cfSortChangePercent => _it ? 'Variazione %' : 'Change %';
  String get cfSortHighestFirst => _it ? 'Dal più alto' : 'Highest first';
  String get cfSortLowestFirst => _it ? 'Dal più basso' : 'Lowest first';
  // The Expenses list: totals, or averages per transaction.
  String get cfShowTotal => _it ? 'Mostra totali' : 'Show totals';
  String get cfShowAverage => _it ? 'Mostra media per transazione' : 'Show average per transaction';
  String get cfSortAverage => _it ? 'Media' : 'Average';
  String cfPerTransactionHeading(String by) => _it ? '$by · media per transazione' : '$by · avg per transaction';
  String cfAverageShort(String amount) => _it ? 'media $amount' : 'avg $amount';
  String get cfAllTransactions => _it ? 'Tutte le transazioni' : 'All transactions';
  String get cfPerTransactionNote => _it
      ? 'Media per transazione: quanto speso diviso per il numero di transazioni, al netto dei rimborsi collegati. '
            'Il confronto usa le transazioni del periodo confrontato.'
      : 'Average per transaction: what was spent divided by the number of transactions, net of the refunds linked to them. '
            'The comparison uses the transactions of the period compared with.';
  String get cfClearFilter => _it ? 'Cancella' : 'Clear';
  // The Expenses drill-down: a filter's values, added or removed.
  String get cfFilterEdit => _it ? 'Aggiungi o togli' : 'Add or remove';
  // A row with nothing in the period it is compared with.
  String get cfChangeNew => _it ? 'nuovo' : 'new';
  String get cfManage => _it ? 'Gestisci' : 'Manage';
  // Cash Flow overview: the period's spending, income and net, one card each.
  String get cfInPositive => _it ? 'In positivo' : 'In the black';
  String get cfInNegative => _it ? 'In negativo' : 'In the red';
  String cfVs(String period) => _it ? 'rispetto a $period' : 'vs $period';

  /// How the Expenses list adds up, and where else the same Expenses stand.
  String cfExpensesNote(String expenses, String yearByYear, String sankey) => _it
      ? 'Le categorie sono le tue transazioni. Con i rimborsi ricevuti e ciò che nessuna transazione mostra fanno le $expenses: '
            'entrate meno risparmi, come in «$yearByYear» e «$sankey».'
      : 'The categories are your transactions. With the refunds received and what no transaction shows, they add up to the '
            '$expenses: income less savings, as in "$yearByYear" and "$sankey".';
  String get cfAllCategories => _it ? 'Tutte le categorie' : 'All categories';
  String get cfAllCategoriesAndPlans => _it ? 'Tutte le categorie e i piani' : 'All categories and saving plans';
  String get cfRefundsNote => _it ? 'Soldi tornati per cose comprate' : 'Money back for things you bought';
  String get cfUntrackedExpensesNote =>
      _it ? 'Spese che nessuna transazione mostra: contanti, conti non importati' : 'Expenses no transaction shows: cash, accounts not imported';
  String get cfUntrackedIncomeNote => _it
      ? 'I risparmi sono cresciuti senza un\'entrata registrata: interessi, regali, rendimenti'
      : 'Savings grew with no income recorded: interest, gifts, returns';
  String get cfYearByYear => _it ? 'Anno per anno' : 'Year by year';
  String get cfMonthByMonth => _it ? 'Mese per mese' : 'Month by month';
  String get cfTrends => _it ? 'Andamenti' : 'Trends';
  String get cfTrendsSubtitle =>
      _it ? 'Risparmi, uscite e velocità giorno per giorno, con medie mobili' : 'Daily saving, expenses and velocity, with moving averages';
  String get cfViewChart => _it ? 'Grafico' : 'Chart';
  String get cfViewTable => _it ? 'Tabella' : 'Table';
  String get cfViewYoY => _it ? 'Anno su anno' : 'Year-over-year';
  String get cfTotals => _it ? 'Totali' : 'Totals';
  String get cfMonthlyAverage => _it ? 'Media mensile' : 'Monthly average';
  // The average of a period's parts: [amount] a day, a week, a month, a year.
  String cfAveragePerDay(String amount) => _it ? 'Media di $amount al giorno' : 'Average of $amount a day';
  String cfAveragePerWeek(String amount) => _it ? 'Media di $amount a settimana' : 'Average of $amount a week';
  String cfAveragePerMonth(String amount) => _it ? 'Media di $amount al mese' : 'Average of $amount a month';
  String cfAveragePerYear(String amount) => _it ? "Media di $amount all'anno" : 'Average of $amount a year';
  String get cfChartLines => _it ? 'Linee' : 'Lines';
  String get cfChartBars => _it ? 'Barre' : 'Bars';

  /// Chip label of a price-change period unit (d, w, m, y, WTD, MTD, YTD, All).
  String priceChangeUnitLabel(String unit) => switch (unit) {
    'd' => _it ? 'g' : 'd',
    'w' => _it ? 's' : 'w',
    'y' => _it ? 'a' : 'y',
    'All' => _it ? 'Tutto' : 'All',
    _ => unit, // m, WTD, MTD, YTD read the same in both languages
  };
  // Pillar detail.
  String pillarOverAssigned(String asset) => _it
      ? 'Non puoi assegnare a questo pilastro più unità di $asset di quelle disponibili.'
      : 'Cannot assign more units of $asset to this pillar than are available.';
  String pillarUnpricedExcluded(int n) => _it
      ? (n == 1 ? '1 asset senza prezzo o tasso di cambio escluso dal valore' : '$n asset senza prezzo o tasso di cambio esclusi dal valore')
      : (n == 1
            ? '1 asset without a price or exchange rate excluded from the value'
            : '$n assets without a price or exchange rate excluded from the value');

  // ── Totals, exclusions & footnotes ──────────────────────────
  String get costBasisUnknown => _it ? 'Costo di carico sconosciuto' : 'Cost basis unknown';
  String get costBasisUnknownHint => _it
      ? 'Un acquisto non ha un tasso di cambio per la sua data: nessun guadagno è calcolato su un costo parziale'
      : 'A buy has no exchange rate for its date: no gain is computed against a partial cost';
  String eventQuantityShort(String qty) => _it ? 'qtà: $qty' : 'qty: $qty';
  String pillarPerformanceExcluded(int n) => _it
      ? (n == 1
            ? '1 asset senza prezzo o tasso di cambio escluso dal rendimento'
            : '$n asset senza prezzo o tasso di cambio esclusi dal rendimento')
      : (n == 1
            ? '1 asset without a price or exchange rate excluded from the performance'
            : '$n assets without a price or exchange rate excluded from the performance');
  String pillarValueAndPerformanceExcluded(int n) => _it
      ? (n == 1
            ? '1 asset senza prezzo o tasso di cambio escluso dal valore e dal rendimento'
            : '$n asset senza prezzo o tasso di cambio esclusi dal valore e dal rendimento')
      : (n == 1
            ? '1 asset without a price or exchange rate excluded from the value and the performance'
            : '$n assets without a price or exchange rate excluded from the value and the performance');
  String incomeFxExcluded(int n) => _it
      ? (n == 1 ? '1 voce di reddito senza tasso di cambio esclusa dai calcoli' : '$n voci di reddito senza tasso di cambio escluse dai calcoli')
      : (n == 1
            ? '1 income entry without an exchange rate excluded from the figures'
            : '$n income entries without an exchange rate excluded from the figures');
  String unpricedExcludedFromTotal(int n) => _it
      ? (n == 1
            ? '1 elemento senza prezzo o tasso di cambio escluso dal totale'
            : '$n elementi senza prezzo o tasso di cambio esclusi dal totale')
      : (n == 1
            ? '1 item without a price or exchange rate excluded from the total'
            : '$n items without a price or exchange rate excluded from the total');
  String unpricedExcludedFromTotals(int n) => _it
      ? (n == 1
            ? '1 elemento senza prezzo o tasso di cambio escluso dai totali'
            : '$n elementi senza prezzo o tasso di cambio esclusi dai totali')
      : (n == 1
            ? '1 item without a price or exchange rate excluded from the totals'
            : '$n items without a price or exchange rate excluded from the totals');

  // ── Charts ──────────────────────────────────────────────────
  String chartAssetNumbered(int id) => _it ? 'Attività $id' : 'Asset $id';
  String chartEventNumbered(int id) => _it ? 'Evento $id' : 'Event $id';

  // ── Portfolio model validation ─────────────────────────────
  // Portfolio model checks (PortfolioModelValidationException.localizedMessages);
  // the English wording is the checks' own, word for word.
  String get portfolioModelNameRequired => _it ? 'il nome è obbligatorio' : 'name is required';
  String portfolioModelMissingId(String? path) {
    final where = path == null ? '' : ' in $path';
    return _it ? 'ID del modello mancante$where' : 'missing model ID$where';
  }

  String portfolioModelInvalidWeight(String weight, String model) =>
      _it ? 'peso "$weight" non valido in $model' : 'invalid weight "$weight" in $model';
  String get portfolioModelNoItems => _it ? 'serve almeno una riga' : 'at least one item is required';

  /// Row [row] (1-based) of the model named [model], when given.
  String portfolioModelRow(int row, String? model) {
    final label = _it ? 'riga $row' : 'row $row';
    return model == null ? label : '$model $label';
  }

  String portfolioModelIsinRequired(String row) => _it ? '$row: l\'ISIN è obbligatorio' : '$row: ISIN is required';
  String portfolioModelIsinMalformed(String row) => _it ? '$row: ISIN non valido' : '$row: ISIN is malformed';
  String portfolioModelWeightNotPositive(String row) => _it ? '$row: il peso deve essere positivo' : '$row: weight must be positive';
  String portfolioModelDuplicateIsin(String row, String isin) => _it ? '$row: ISIN $isin duplicato' : '$row: duplicate ISIN $isin';
  String portfolioModelWeightsTotal(String total) =>
      _it ? 'i pesi devono sommare al 100% (totale $total%)' : 'weights must sum to 100% (got $total%)';

  // ── Edit forms ─────────────────────────────────────────────
  String get stepCountInvalid => _it ? 'Inserisci un numero intero da 1 in su' : 'Enter a whole number from 1';
  String get balanceAfterComputedHint =>
      _it ? 'Calcolato dall\'impostazione del saldo del conto a ogni salvataggio' : 'Computed by the account\'s balance setting on every save';

  // ── Import & balance settings ──────────────────────────────
  /// [importReplaceAborted] of a refused replacement whose first day is not known.
  String importReplaceAbortedUndated(int rejected, int existing) => _replaceAborted(rejected, existing);

  String _replaceAborted(int rejected, int existing, {String? from}) {
    if (_it) {
      final rows = rejected == 1 ? '1 riga non può essere salvata' : '$rejected righe non possono essere salvate';
      final replacing = from == null ? 'la sostituzione' : 'sostituire i movimenti dal $from in poi';
      final deleted = existing == 1 ? '1 movimento esistente senza rimpiazzarlo' : '$existing movimenti esistenti senza rimpiazzarli';
      final fix = rejected == 1 ? 'correggi la riga indicata sopra' : 'correggi le righe indicate sopra';
      return 'Importazione annullata: $rows, quindi $replacing avrebbe eliminato $deleted. Nulla è stato modificato: $fix e reimporta.';
    }
    final rows = rejected == 1 ? '1 row' : '$rejected rows';
    final replacing = from == null ? 'the replacement' : 'replacing $from onward';
    final deleted = existing == 1 ? '1 existing transaction without replacing it' : '$existing existing transactions without replacing them';
    final fix = rejected == 1 ? 'fix the row listed above' : 'fix the rows listed above';
    return 'Aborted: $rows could not be stored, so $replacing would have deleted $deleted. Nothing was changed — $fix and re-import.';
  }

  /// The balance dialog applies only what it can save: saved import settings
  /// it cannot read are neither rewritten nor recalculated over.
  String get balanceSettingsUnreadable => _it
      ? 'Le impostazioni di importazione salvate di questo conto non sono leggibili e la nuova modalità del saldo non può esservi salvata: '
            'non è stato ricalcolato nulla. Reimporta un estratto conto per salvare nuove impostazioni.'
      : 'The saved import settings of this account cannot be read, so the new balance mode cannot be saved with them: '
            'nothing was recalculated. Import a statement again to save new settings.';

  // ── Import base currency ───────────────────────────────────
  /// Incomes and asset events are recorded in the stored base currency: an
  /// import of them waits until it has loaded, never runs in a guessed one.
  String get importBaseCurrencyLoading =>
      _it ? 'La valuta di base non è ancora caricata: riprova tra un momento.' : 'The base currency has not loaded yet: try again in a moment.';

  /// An asset import with no currency column: what it records in [currency].
  String importBaseCurrencyAssumed(String currency) => _it
      ? 'Nessuna colonna valuta mappata: gli eventi e le nuove attività sono registrati nella valuta di base ($currency).'
      : 'No currency column mapped: the events and any new assets are recorded in the base currency ($currency).';

  // ── Drive sign-in ──────────────────────────────────────────
  /// An interactive Drive sign-in that did not complete: cancelled, no
  /// browser to open, no consent in time, or the account did not answer.
  String get driveSignInFailed =>
      _it ? 'Accesso a Google Drive non completato. Riprova.' : 'Google Drive sign-in did not complete. Please try again.';

  // ── Health KPI definitions ─────────────────────────────────
  /// A ratio over the net worth when the net worth is zero or negative: N/A,
  /// and not for want of data.
  String get kpiNetWorthNotPositive =>
      _it ? 'Non significativo: il patrimonio netto è zero o negativo' : 'Not meaningful: net worth is zero or negative';

  // ── Lists & dialogs ────────────────────────────────────────
}

# Brief: browser and grabber screens (Flutter)

Owns: `lib/features/{browser,grabber}` and their tests.
Boards: B1 to B17, G1 to G4, FoundMedia*, Quality, Intercept, PageTools, Tabs*, Bookmarks, History, CantLoad, ClearData. No board: find bar, bookmark edit and new folder, permission prompt, pop-up bar, external app prompt, site settings list and page, block list prompt (D12). Build those from existing sheets and rows (D10).
The page is an Android platform view `trawl/browser` (`AndroidView` through `PlatformViewLink` with a surface-based view); in tests use a coloured box behind a provider. Bars hide on scroll as Kuber's header does. Sheets over the page must not rebuild it.
Found files go to the quality sheet for streams and to the Add editor for files, through `BrowserApi.specFor`. Incognito uses the incognito colours from `TrawlTokens`.

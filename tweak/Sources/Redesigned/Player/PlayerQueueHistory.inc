#pragma mark - the player

- (NSArray<SPTPlayerTrack *> *)carry {
    return _historyTracker.carry;
}

- (void)djQueueChanged {
    if ([self queueIsVisible] && djOwnsQueue(SGPlayerState())) [self takeState:SGPlayerState()];
}

- (void)showPlayerState:(SPTPlayerState *)state key:(NSArray *)key {
    BOOL keepHistory = _musicStyle && key && [SGQueueHistoryTrackKey(_current) isEqualToString:SGQueueHistoryTrackKey(state.track)];
    if (!keepHistory) _optimisticMove = NO;
    NSArray *past = keepHistory ? _historyTracker.rawPast : SGQueueHistoryStatePast(state);
    BOOL dj = djOwnsQueue(state);
    SGDJPlayableSnapshot *snapshot = dj ? SGDJQueuePlayableSnapshot() : nil;
    NSArray *next = dj ? snapshot.tracks : (_optimisticMove || _pendingMove ? _tracks : SGPlayerUpcomingTracks(state, kMaxRows));
    [self showTracks:next past:past current:state.track dj:snapshot];
}

static inline uint64_t sgHashMix(uint64_t h, uint64_t v) {
    h ^= v;
    h *= 1099511628211ULL;
    return h;
}

static inline uint64_t sgHashTrackAlbum(uint64_t h, SPTPlayerTrack *track) {
    if (!track) return sgHashMix(h, 0);
    h = sgHashMix(h, (uint64_t)(uintptr_t)track);
    NSString *album = SGTrackAlbumURI(track);
    h = sgHashMix(h, album ? (uint64_t)album.hash : 0);
    h = sgHashMix(h, album.length);
    return h;
}

static uint64_t sgStateArtworkDigest(SPTPlayerState *state, NSUInteger *countOut) {
    uint64_t h = 1469598103934665603ULL;
    NSUInteger count = 0;
    if (state.track) {
        h = sgHashTrackAlbum(h, state.track);
        count++;
    }
    NSArray *future = [state respondsToSelector:@selector(future)] ? state.future : nil;
    if ([future isKindOfClass:NSArray.class]) {
        h = sgHashMix(h, future.count);
        for (SPTPlayerTrack *track in future) {
            h = sgHashTrackAlbum(h, track);
            count++;
        }
    }
    NSArray *past = SGQueueHistoryStatePast(state);
    h = sgHashMix(h, past.count);
    for (SPTPlayerTrack *track in past) {
        h = sgHashTrackAlbum(h, track);
        count++;
    }
    if (countOut) *countOut = count;
    return h;
}

- (void)takeState:(SPTPlayerState *)state {
    BOOL dj = djOwnsQueue(state);
    if (state != SGPlayerState() || _reordering) return;
    id source = SGPublishedPlayer();
    if (dj != _djOwned || _reportPlayer != source) {
        [self resetSwipe];
        _lastQueueWritable = NO;
        _pendingMove = nil;
        _reportPlayer = source;
        _djOwned = dj;
        ++_fetchGeneration;
        _fetching = _optimisticMove = NO;
        _reportedKey = _completedKey = nil;
        _snapshot = nil;
        [self releaseSubmission];
    }
    NSArray *key = reportKey(state);
    if (_musicStyle) {
        [_historyTracker notePast:_historyTracker.carrying ? SGQueueHistoryStatePast(state) : nil
                          current:state.track
                    authoritative:(key == nil)];
    }
    if (![self queueIsVisible]) {
        [self suspendQueue];
        return;
    }
    if (_pendingMove && (![_reportedKey[0][0] isEqual:key[0][0]] || ![_reportedKey[1] isEqual:key[1]] ||
                         ![_reportedKey[2] isEqual:key[2]])) _pendingMove = nil;
    BOOL sameReport = [_reportedKey isEqual:key];
    BOOL needsSync = _needsSync;
    _needsSync = NO;
    if (sameReport) {
        if (needsSync) {
            [self showPlayerState:state key:key];
            if (!_fetching && ![_completedKey isEqual:key]) [self refreshQueue];
        } else {
            if (SGAlbumCoverHasStills() || _hasAlbumFrames) {
                NSUInteger count = 0;
                uint64_t digest = sgStateArtworkDigest(state, &count);
                if (!_artworkDigestValid || digest != _artworkDigest || count != _artworkCount) {
                    _artworkDigest = digest;
                    _artworkCount = count;
                    _artworkDigestValid = YES;
                    [self reconcileArtwork:state repaint:YES];
                }
            }
            [self updateHistoryVisibility];
        }
        return;
    }
    _artworkDigestValid = NO;
    if (_pendingMove && _snapshot) {
        // Keep UIKit's drop in view until the new revision provides a write base.
        NSArray *preview = _pendingMove(_snapshot);
        if (preview) _tracks = SGQueueHistoryFilterTracks(preview, kMaxRows, NO);
    }
    _reportedKey = key;
    _snapshot = nil;
    _completedKey = nil;
    [self showPlayerState:state key:key];
    if (key && !_fetching) [self refreshQueue];
}

- (void)updateHistoryVisibility {
    if (!_heldShow && _showsHistory != SGFlag(SGRKeyPlayerQueueHistory, YES))
        [self showTracks:_tracks past:_historyTracker.rawPast current:_current dj:_displayedDJ];
}

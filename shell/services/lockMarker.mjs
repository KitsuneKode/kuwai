export function initial() {
    return { locked: false, revision: 0, completed: 0, writing: 0 };
}

export function request(marker, locked) {
    return Object.assign({}, marker, { locked: !!locked, revision: marker.revision + 1 });
}

export function next(marker) {
    if (marker.writing || marker.revision === marker.completed) return null;
    return { revision: marker.revision, locked: marker.locked };
}

export function started(marker, write) {
    return Object.assign({}, marker, { writing: write.revision });
}

export function finished(marker) {
    if (!marker.writing) return marker;
    return Object.assign({}, marker, { completed: marker.writing, writing: 0 });
}

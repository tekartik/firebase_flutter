import 'package:cloud_firestore/cloud_firestore.dart' as native;
import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:tekartik_firebase/firebase_mixin.dart';
import 'package:tekartik_firebase_firestore/firestore_mixin.dart';
import 'package:tekartik_firebase_flutter/firebase_flutter.dart';

import 'aggregate_query_flutter.dart';
import 'document_snapshot_flutter.dart';
import 'import.dart';
import 'import_firestore.dart';

/// Sentinel value to check whether user passed values explicitly through .where() method
@internal
const notSetQueryParam = Object();

/// A plugin error as a [FirestoreException], still a plugin
/// [native.FirebaseException] for the catches written for cloud_firestore.
class _FirestoreExceptionFlutter extends FirestoreException
    implements native.FirebaseException {
  final native.FirebaseException nativeException;

  _FirestoreExceptionFlutter(this.nativeException)
    : super(
        nativeException.code,
        nativeException.message ?? nativeException.code,
        details: nativeException,
      );

  @override
  String get plugin => nativeException.plugin;

  @override
  StackTrace? get stackTrace => nativeException.stackTrace;

  @override
  String toString() => 'FirestoreExceptionFlutter($nativeException)';
}

/// [error] as a [FirestoreException] if it is a plugin error.
Object _firestoreError(Object error) =>
    error is native.FirebaseException && error is! FirestoreException
    ? _FirestoreExceptionFlutter(error)
    : error;

/// Runs [action], its plugin errors thrown as [FirestoreException].
Future<T> _wrapErrors<T>(Future<T> Function() action) async {
  try {
    return await action();
  } catch (e, st) {
    Error.throwWithStackTrace(_firestoreError(e), st);
  }
}

FirestoreServiceFlutter? _firestoreServiceFlutter;

FirestoreService get firestoreService => firestoreServiceFlutter;

/// The flutter firestore service, a single instance (its firestore per app is
/// cached).
FirestoreService get firestoreServiceFlutter =>
    _firestoreServiceFlutter ??= FirestoreServiceFlutter();

class FirestoreServiceFlutter
    with FirebaseProductServiceMixin<Firestore>, FirestoreServiceDefaultMixin
    implements FirestoreService {
  @override
  FirestoreFlutterImpl firestore(App app) {
    return getInstance(app, () {
      assert(app is FirebaseAppFlutter, 'invalid firebase app type');
      var appFlutter = app as FirebaseAppFlutter;
      // The default instance for the default app.
      return FirestoreFlutterImpl(
        this,
        appFlutter,
        native.FirebaseFirestore.instanceFor(app: appFlutter.nativeInstance!),
      );
    });
  }

  FirestoreServiceFlutter();

  @override
  bool get supportsQuerySelect => false;

  @override
  bool get supportsDocumentSnapshotTime => false;

  @override
  bool get supportsTimestampsInSnapshots => true;

  @override
  bool get supportsTimestamps => true;

  // start/end At/After/Before a document snapshot.
  @override
  bool get supportsQuerySnapshotCursor => true;

  @override
  bool get supportsFieldValueArray => true;

  @override
  bool get supportsFieldValueIncrement => true;

  @override
  bool get supportsTrackChanges => true;

  @override
  bool get supportsAggregateQueries => true;

  @override
  bool get supportsVectorValue => true;

  @override
  bool get supportsBlobs => true;
}

abstract class FirestoreFlutter implements Firestore {}

class FirestoreFlutterImpl
    with FirebaseAppProductMixin<Firestore>, FirestoreDefaultMixin
    implements FirestoreFlutter {
  @override
  final FirestoreServiceFlutter service;
  final native.FirebaseFirestore nativeInstance;

  final FirebaseAppFlutter appFlutter;
  FirestoreFlutterImpl(this.service, this.appFlutter, this.nativeInstance);

  Future<void> nativeUseFirestoreEmulator(String host, int port) async {
    nativeInstance.settings = native.Settings(
      host: '$host:$port',
      sslEnabled: false,
      persistenceEnabled: false,
    );
    nativeInstance.useFirestoreEmulator(host, port, automaticHostMapping: true);
  }

  @override
  WriteBatch batch() => WriteBatchFlutter(nativeInstance.batch());

  @override
  CollectionReference collection(String path) =>
      _wrapCollectionReference(this, nativeInstance.collection(path));

  @override
  QueryFlutter collectionGroup(String collectionId) =>
      _wrapQuery(this, nativeInstance.collectionGroup(collectionId));

  @override
  DocumentReference doc(String path) =>
      wrapDocumentReference(this, nativeInstance.doc(path));

  @override
  Future<T> runTransaction<T>(
    FutureOr<T> Function(Transaction transaction) updateFunction,
  ) {
    return _wrapErrors(
      () => nativeInstance.runTransaction((nativeTransaction) async {
        var transaction = TransactionFlutter(this, nativeTransaction);
        return await updateFunction(transaction);
      }),
    );
  }

  @override
  void settings(FirestoreSettings settings) {
    nativeInstance.settings = const native.Settings();
  }

  @override
  Future<List<DocumentSnapshot>> getAll(List<DocumentReference> refs) async {
    return await Future.wait(refs.map((ref) => ref.get()));
  }

  @override
  FirebaseApp get app => appFlutter;
}

class TransactionFlutter implements Transaction {
  final Firestore firestore;
  final native.Transaction nativeInstance;

  TransactionFlutter(this.firestore, this.nativeInstance);

  @override
  void delete(DocumentReference documentRef) {
    // ok to ignore the future here
    nativeInstance.delete(_unwrapDocumentReference(documentRef)!);
  }

  @override
  Future<DocumentSnapshot> get(DocumentReference documentRef) => _wrapErrors(
    () async => _wrapDocumentSnapshot(
      firestore,
      await nativeInstance.get(_unwrapDocumentReference(documentRef)!),
    ),
  );

  @override
  void set(
    DocumentReference documentRef,
    Map<String, Object?> data, [
    SetOptions? options,
  ]) {
    // Warning merge is not handle yet!
    nativeInstance.set(
      _unwrapDocumentReference(documentRef)!,
      documentDataToFlutterData(DocumentData(data)),
      unwrapSetOption(options),
    );
  }

  @override
  void update(DocumentReference documentRef, Map<String, Object?> data) {
    nativeInstance.update(
      _unwrapDocumentReference(documentRef)!,
      documentDataToFlutterData(DocumentData(data)),
    );
  }
}

native.SetOptions? unwrapSetOption(SetOptions? options) =>
    options == null ? null : native.SetOptions(merge: options.merge ?? false);

SetOptions wrapSetOption(native.SetOptions options) =>
    SetOptions(merge: options.merge ?? false);

class WriteBatchFlutter implements WriteBatch {
  final native.WriteBatch nativeInstance;

  WriteBatchFlutter(this.nativeInstance);

  @override
  Future commit() => _wrapErrors(() => nativeInstance.commit());

  @override
  void delete(DocumentReference? ref) =>
      nativeInstance.delete(_unwrapDocumentReference(ref!)!);

  @override
  void set(
    DocumentReference ref,
    Map<String, Object?> data, [
    SetOptions? options,
  ]) {
    nativeInstance.set(
      _unwrapDocumentReference(ref)!,
      documentDataToFlutterData(DocumentData(data)),
      unwrapSetOption(options),
    );
  }

  @override
  void update(DocumentReference ref, Map<String, Object?> data) =>
      nativeInstance.update(
        _unwrapDocumentReference(ref)!,
        documentDataToFlutterData(DocumentData(data)),
      );
}

// for both native and not
bool isCommonValue(Object? value) {
  return (value == null ||
      value is String ||
      // value is DateTime ||
      value is num ||
      value is bool);
}

List<Object?>? toNativeValues(Iterable<Object?>? values) =>
    values?.map((e) => toNativeValue(e)).toList(growable: false);

dynamic toNativeValue(Object? value) {
  if (isCommonValue(value)) {
    return value;
  } else if (value is Timestamp) {
    return native.Timestamp(value.seconds, value.nanoseconds);
  } else if (value is DateTime) {
    return native.Timestamp.fromDate(value);
  } else if (value is Iterable) {
    return toNativeValues(value);
  } else if (value is Map) {
    return value.map<String, Object?>(
      (key, value) => MapEntry(key as String, toNativeValue(value)),
    );
  } else if (value is FieldValue) {
    if (FieldValue.delete == value) {
      return native.FieldValue.delete();
    } else if (FieldValue.serverTimestamp == value) {
      return native.FieldValue.serverTimestamp();
    } else if (value.type == FieldValueType.arrayUnion) {
      return native.FieldValue.arrayUnion(toNativeValues(value.data as List)!);
    } else if (value.type == FieldValueType.arrayRemove) {
      return native.FieldValue.arrayRemove(toNativeValues(value.data as List)!);
    } else if (value is FieldValueIncrement) {
      return native.FieldValue.increment(value.data);
    }
  } else if (value is DocumentReferenceFlutter) {
    return value.nativeInstance;
  } else if (value is Blob) {
    return native.Blob(value.data);
  } else if (value is GeoPoint) {
    return native.GeoPoint(
      value.latitude.toDouble(),
      value.longitude.toDouble(),
    );
  } else if (value is VectorValue) {
    return native.VectorValue(value.toArray());
  }

  throw 'not supported $value type ${value.runtimeType}';
}

dynamic fromNativeValue(Firestore firestore, Object? nativeValue) {
  if (isCommonValue(nativeValue)) {
    return nativeValue;
  }
  if (nativeValue is Iterable) {
    return nativeValue
        .map((nativeValue) => fromNativeValue(firestore, nativeValue))
        .toList();
  } else if (nativeValue is Map) {
    return nativeValue.map<String, Object?>(
      (key, nativeValue) =>
          MapEntry(key as String, fromNativeValue(firestore, nativeValue)),
    );
  } else if (native.FieldValue.delete() == nativeValue) {
    return FieldValue.delete;
  } else if (native.FieldValue.serverTimestamp() == nativeValue) {
    return FieldValue.serverTimestamp;
  } else if (nativeValue is native.DocumentReference) {
    return DocumentReferenceFlutter(
      firestore,
      (nativeValue as native.DocumentReference<Map<String, Object?>>),
    );
  } else if (nativeValue is native.Blob) {
    return Blob(nativeValue.bytes);
  } else if (nativeValue is native.GeoPoint) {
    return GeoPoint(nativeValue.latitude, nativeValue.longitude);
  } else if (nativeValue is native.Timestamp) {
    return Timestamp(nativeValue.seconds, nativeValue.nanoseconds);
  } else if (nativeValue is native.VectorValue) {
    return VectorValue(nativeValue.toArray());
  } else if (nativeValue is DateTime) {
    // Compat
    return Timestamp.fromDateTime(nativeValue);
  } else {
    throw 'not supported $nativeValue type ${nativeValue.runtimeType}';
  }
}

Map<String, Object?> documentDataToFlutterData(DocumentData data) {
  var map = data.asMap();
  return toNativeValue(map) as Map<String, Object?>;
}

DocumentData documentDataFromFlutterData(Firestore firestore, Map nativeMap) {
  var map = fromNativeValue(firestore, nativeMap) as Map<String, Object?>;
  return DocumentData(map);
}

/// Stream errors of the plugin as [FirestoreException].
StreamTransformer<T, T> _errorTransformer<T>() =>
    StreamTransformer<T, T>.fromHandlers(
      handleError: (error, stackTrace, sink) =>
          sink.addError(_firestoreError(error), stackTrace),
    );

QueryFlutter _wrapQuery(
  Firestore firestore,
  native.Query<Map<String, Object?>> nativeInstance, {
  QueryInfo? queryInfo,
}) => QueryFlutter(firestore, nativeInstance, queryInfo);

class QueryFlutter
    with QueryDefaultMixin, FirestoreQueryExecutorMixin
    implements Query, HasQueryInfo {
  @override
  final Firestore firestore;
  final native.Query<Map<String, Object?>> nativeInstance;
  @override
  final QueryInfo? queryInfo;

  QueryFlutter(this.firestore, this.nativeInstance, [this.queryInfo]);

  /// A cursor at a document [snapshot] ([atDocument]) or at [values] ([at]),
  /// [queryInfo] updated by [setInfo].
  Query _cursor({
    required DocumentSnapshot? snapshot,
    required List? values,
    required native.Query<Map<String, Object?>> Function(
      native.DocumentSnapshot<Map<String, Object?>> snapshot,
    )
    atDocument,
    required native.Query<Map<String, Object?>> Function(List<Object?> values)
    at,
    required void Function(QueryInfo queryInfo) setInfo,
  }) {
    var newQueryInfo = (queryInfo?.clone() ?? QueryInfo());
    setInfo(newQueryInfo);
    return _wrapQuery(
      firestore,
      snapshot != null
          ? atDocument(snapshot.flutter.nativeInstance)
          : at(toNativeValues(values ?? const <Object?>[])!),
      queryInfo: newQueryInfo,
    );
  }

  @override
  Query endAt({DocumentSnapshot? snapshot, List? values}) => _cursor(
    snapshot: snapshot,
    values: values,
    atDocument: nativeInstance.endAtDocument,
    at: nativeInstance.endAt,
    setInfo: (info) => info.endAt(snapshot: snapshot, values: values),
  );

  @override
  Query endBefore({DocumentSnapshot? snapshot, List? values}) => _cursor(
    snapshot: snapshot,
    values: values,
    atDocument: nativeInstance.endBeforeDocument,
    at: nativeInstance.endBefore,
    setInfo: (info) => info.endBefore(snapshot: snapshot, values: values),
  );

  @override
  Future<QuerySnapshot> get() => _wrapErrors(
    () async => _wrapQuerySnapshot(firestore, await nativeInstance.get()),
  );

  /// Simplifies aggregate response.
  @override
  Future<int> count() =>
      _wrapErrors(() async => (await nativeInstance.count().get()).count!);

  @override
  Query limit(int limit) {
    return _wrapQuery(
      firestore,
      nativeInstance.limit(limit),
      queryInfo: (queryInfo?.clone() ?? QueryInfo())..limit = limit,
    );
  }

  @override
  Stream<QuerySnapshot> onSnapshot({bool includeMetadataChanges = false}) {
    var transformer = StreamTransformer.fromHandlers(
      handleData:
          (
            native.QuerySnapshot<Map<String, Object?>> nativeQuerySnapshot,
            EventSink<QuerySnapshot> sink,
          ) {
            sink.add(_wrapQuerySnapshot(firestore, nativeQuerySnapshot));
          },
    );
    return nativeInstance
        .snapshots(includeMetadataChanges: includeMetadataChanges)
        .transform(transformer)
        .transform(_errorTransformer());
  }

  @override
  Query orderBy(String key, {bool? descending}) {
    var desc = descending ?? false;
    var newQueryInfo = (queryInfo?.clone() ?? QueryInfo())
      ..orderBys.add(OrderByInfo(fieldPath: key, ascending: !desc));
    return _wrapQuery(
      firestore,
      nativeInstance.orderBy(key, descending: desc),
      queryInfo: newQueryInfo,
    );
  }

  @override
  Query orderById({bool? descending}) {
    var desc = descending ?? false;
    var newQueryInfo = (queryInfo?.clone() ?? QueryInfo())
      ..orderBys.add(
        OrderByInfo(fieldPath: firestoreNameFieldPath, ascending: !desc),
      );
    return _wrapQuery(
      firestore,
      nativeInstance.orderBy(native.FieldPath.documentId, descending: desc),
      queryInfo: newQueryInfo,
    );
  }

  @override
  Query select(List<String> keyPaths) {
    return _wrapQuery(
      firestore,
      nativeInstance,
      queryInfo: (queryInfo?.clone() ?? QueryInfo())..selectKeyPaths = keyPaths,
    );
  }

  @override
  Query startAfter({DocumentSnapshot? snapshot, List? values}) => _cursor(
    snapshot: snapshot,
    values: values,
    atDocument: nativeInstance.startAfterDocument,
    at: nativeInstance.startAfter,
    setInfo: (info) => info.startAfter(snapshot: snapshot, values: values),
  );

  @override
  Query startAt({DocumentSnapshot? snapshot, List? values}) => _cursor(
    snapshot: snapshot,
    values: values,
    atDocument: nativeInstance.startAtDocument,
    at: nativeInstance.startAt,
    setInfo: (info) => info.startAt(snapshot: snapshot, values: values),
  );

  @override
  Query where(
    String fieldPath, {
    Object? isEqualTo = notSetQueryParam,
    Object? isLessThan = notSetQueryParam,
    Object? isLessThanOrEqualTo = notSetQueryParam,
    Object? isGreaterThan = notSetQueryParam,
    Object? isGreaterThanOrEqualTo = notSetQueryParam,
    Object? arrayContains = notSetQueryParam,
    List<Object?>? arrayContainsAny,
    List<Object?>? whereIn,
    bool? isNull,
  }) {
    // Every condition set, in one native where call like cloud_firestore.
    var newQueryInfo = (queryInfo?.clone() ?? QueryInfo());
    var nativeConditions = <Symbol, Object?>{};
    void addValue(Symbol name, Object? value, WhereInfo whereInfo) {
      if (value != notSetQueryParam) {
        nativeConditions[name] = toNativeValue(value);
        newQueryInfo.addWhere(whereInfo);
      }
    }

    addValue(
      #isEqualTo,
      isEqualTo,
      // isEqualTo: null is an isNull: true filter (like cloud_firestore).
      isEqualTo == null
          ? WhereInfo(fieldPath, isNull: true)
          : WhereInfo(fieldPath, isEqualTo: isEqualTo),
    );
    addValue(
      #isLessThan,
      isLessThan,
      WhereInfo(fieldPath, isLessThan: isLessThan),
    );
    addValue(
      #isLessThanOrEqualTo,
      isLessThanOrEqualTo,
      WhereInfo(fieldPath, isLessThanOrEqualTo: isLessThanOrEqualTo),
    );
    addValue(
      #isGreaterThan,
      isGreaterThan,
      WhereInfo(fieldPath, isGreaterThan: isGreaterThan),
    );
    addValue(
      #isGreaterThanOrEqualTo,
      isGreaterThanOrEqualTo,
      WhereInfo(fieldPath, isGreaterThanOrEqualTo: isGreaterThanOrEqualTo),
    );
    addValue(
      #arrayContains,
      arrayContains,
      WhereInfo(fieldPath, arrayContains: arrayContains),
    );
    if (arrayContainsAny != null) {
      nativeConditions[#arrayContainsAny] = toNativeValues(arrayContainsAny);
      newQueryInfo.addWhere(
        WhereInfo(
          fieldPath,
          arrayContainsAny: arrayContainsAny.whereType<Object>().toList(),
        ),
      );
    }
    if (whereIn != null) {
      nativeConditions[#whereIn] = toNativeValues(whereIn);
      newQueryInfo.addWhere(
        WhereInfo(fieldPath, whereIn: whereIn.whereType<Object>().toList()),
      );
    }
    if (isNull != null) {
      nativeConditions[#isNull] = isNull;
      newQueryInfo.addWhere(WhereInfo(fieldPath, isNull: isNull));
    }
    var nativeQuery =
        Function.apply(nativeInstance.where, [fieldPath], nativeConditions)
            as native.Query<Map<String, Object?>>;
    return _wrapQuery(firestore, nativeQuery, queryInfo: newQueryInfo);
  }

  @override
  AggregateQuery aggregate(List<AggregateField> fields) {
    return AggregateQueryFlutter(this, fields);
  }
}

mixin PathReferenceFlutterMixin {
  @override
  int get hashCode => path.hashCode;

  String get path;

  @override
  bool operator ==(other) =>
      (other is PathReferenceFlutterMixin) && path == other.path;
}

/// cloud_firestore cannot list missing documents, listDocuments is based on
/// get.
class CollectionReferenceFlutter extends QueryFlutter
    with PathReferenceFlutterMixin, CollectionReferenceDefaultMixin
    implements CollectionReference {
  CollectionReferenceFlutter(
    super.firestore,
    native.CollectionReference<Map<String, Object?>> super.nativeInstance,
  );

  @override
  native.CollectionReference<Map<String, Object?>> get nativeInstance =>
      super.nativeInstance as native.CollectionReference<Map<String, Object?>>;

  @override
  Future<DocumentReference> add(Map<String, Object?> data) => _wrapErrors(
    () async => wrapDocumentReference(
      firestore,
      await nativeInstance.add(documentDataToFlutterData(DocumentData(data))),
    ),
  );

  @override
  DocumentReference doc([String? path]) {
    return wrapDocumentReference(firestore, nativeInstance.doc(path));
  }

  @override
  String get id => nativeInstance.id;

  @override
  DocumentReference? get parent {
    var parentPath = url.dirname(path);
    if (parentPath == '.') {
      return null;
    }
    return wrapDocumentReference(
      firestore,
      nativeInstance.firestore.doc(url.dirname(path)),
    );
  }

  @override
  String get path => nativeInstance.path;

  @override
  String toString() => 'CollRef($path)';
}

native.DocumentReference<Map<String, Object?>>? _unwrapDocumentReference(
  DocumentReference ref,
) => (ref as DocumentReferenceFlutter).nativeInstance;

CollectionReferenceFlutter _wrapCollectionReference(
  Firestore firestore,
  native.CollectionReference<Map<String, Object?>> nativeInstance,
) => CollectionReferenceFlutter(firestore, nativeInstance);

DocumentReferenceFlutter wrapDocumentReference(
  Firestore firestore,
  native.DocumentReference<Map<String, Object?>> nativeInstance,
) => DocumentReferenceFlutter(firestore, nativeInstance);

QuerySnapshotFlutter _wrapQuerySnapshot(
  Firestore firestore,
  native.QuerySnapshot<Map<String, Object?>> nativeInstance,
) => QuerySnapshotFlutter(firestore, nativeInstance);

DocumentSnapshotFlutter _wrapDocumentSnapshot(
  Firestore firestore,
  native.DocumentSnapshot<Map<String, Object?>> nativeInstance,
) => DocumentSnapshotFlutter(firestore, nativeInstance);

DocumentChangeFlutter _wrapDocumentChange(
  Firestore firestore,
  native.DocumentChange<Map<String, Object?>> nativeInstance,
) => DocumentChangeFlutter(firestore, nativeInstance);

DocumentChangeType? _wrapDocumentChangeType(
  native.DocumentChangeType nativeInstance,
) {
  switch (nativeInstance) {
    case native.DocumentChangeType.added:
      return DocumentChangeType.added;
    case native.DocumentChangeType.modified:
      return DocumentChangeType.modified;
    case native.DocumentChangeType.removed:
      return DocumentChangeType.removed;
  }
}

class DocumentReferenceFlutter
    with DocumentReferenceDefaultMixin, PathReferenceFlutterMixin
    implements DocumentReference {
  @override
  final Firestore firestore;
  final native.DocumentReference<Map<String, Object?>> nativeInstance;

  DocumentReferenceFlutter(this.firestore, this.nativeInstance);

  @override
  CollectionReference collection(String path) =>
      _wrapCollectionReference(firestore, nativeInstance.collection(path));

  @override
  Future delete() => _wrapErrors(() => nativeInstance.delete());

  @override
  Future<DocumentSnapshot> get() => _wrapErrors(
    () async => _wrapDocumentSnapshot(firestore, await nativeInstance.get()),
  );

  @override
  String get id => nativeInstance.id;

  @override
  Stream<DocumentSnapshot> onSnapshot({bool includeMetadataChanges = false}) {
    var transformer = StreamTransformer.fromHandlers(
      handleData:
          (
            native.DocumentSnapshot<Map<String, Object?>>
            nativeDocumentSnapshot,
            EventSink<DocumentSnapshot> sink,
          ) {
            // devPrint('$this onSnapshot ${nativeDocumentSnapshot.data()}');
            try {
              sink.add(
                _wrapDocumentSnapshot(firestore, nativeDocumentSnapshot),
              );
            } catch (e) {
              if (kDebugMode) {
                print(
                  'onSnapshot.error ${nativeDocumentSnapshot.reference.path}: $e',
                );
              }
              rethrow;
            }
          },
    );
    return nativeInstance
        .snapshots(includeMetadataChanges: includeMetadataChanges)
        .transform(transformer)
        .transform(_errorTransformer());
  }

  // _TODO: implement parent
  @override
  CollectionReference get parent => _wrapCollectionReference(
    firestore,
    nativeInstance.firestore.collection(url.dirname(path)),
  );

  @override
  String get path => nativeInstance.path;

  @override
  Future set(Map<String, Object?> data, [SetOptions? options]) => _wrapErrors(
    () => nativeInstance.set(
      documentDataToFlutterData(DocumentData(data)),
      unwrapSetOption(options),
    ),
  );

  @override
  Future update(Map<String, Object?> data) => _wrapErrors(
    () => nativeInstance.update(documentDataToFlutterData(DocumentData(data))),
  );

  @override
  String toString() => 'DocRef($path)';
}

class QuerySnapshotFlutter implements QuerySnapshotWithCacheInfo {
  final Firestore firestore;
  final native.QuerySnapshot<Map<String, Object?>> nativeInstance;

  QuerySnapshotFlutter(this.firestore, this.nativeInstance);

  @override
  bool get isFromCache => nativeInstance.metadata.isFromCache;

  @override
  List<DocumentSnapshot> get docs => nativeInstance.docs
      .map((nativeInstance) => _wrapDocumentSnapshot(firestore, nativeInstance))
      .toList();

  @override
  List<DocumentChange> get documentChanges => nativeInstance.docChanges
      .map((nativeInstance) => _wrapDocumentChange(firestore, nativeInstance))
      .toList();
}

class DocumentChangeFlutter implements DocumentChange {
  final Firestore firestore;
  final native.DocumentChange<Map<String, Object?>> nativeInstance;

  DocumentChangeFlutter(this.firestore, this.nativeInstance);

  @override
  DocumentSnapshot get document =>
      _wrapDocumentSnapshot(firestore, nativeInstance.doc);

  @override
  int get newIndex => nativeInstance.newIndex;

  @override
  int get oldIndex => nativeInstance.oldIndex;

  @override
  DocumentChangeType get type => _wrapDocumentChangeType(nativeInstance.type)!;
}

extension FirestoreFlutterExt on FirestoreFlutter {
  FirestoreFlutterImpl get _impl => (this as FirestoreFlutterImpl);
  Future<void> useFirestoreEmulator(String host, int port) {
    return _impl.nativeUseFirestoreEmulator(host, port);
  }
}

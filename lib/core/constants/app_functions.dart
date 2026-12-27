import 'package:cloud_functions/cloud_functions.dart';

const String appFunctionsRegion = 'us-central1';

FirebaseFunctions get appFunctions => FirebaseFunctions.instanceFor(region: appFunctionsRegion);

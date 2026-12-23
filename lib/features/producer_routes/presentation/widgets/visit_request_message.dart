import '../../data/models/journey_schedule.dart';
import '../../data/models/shared_journey.dart';

String visitRequestMessage(SharedJourney journey, {String? buyerName}) {
  final name = buyerName?.trim();
  final stop = journey.points
      .where((point) => point.state != 'completada' && point.state != 'omitida')
      .firstOrNull;
  return 'Hola${name == null || name.isEmpty ? '' : ', soy $name'}. '
      'Vi tu recorrido publicado'
      '${stop == null ? '' : ' y la parada «${stop.name}»'}'
      '${stop?.arrival == null ? '' : ', con horario compartido del ${EcuadorClock.format(stop!.arrival)} (Ecuador)'}.'
      ' Me gustaría solicitar una visita. ¿Podrías confirmarme si es posible?';
}

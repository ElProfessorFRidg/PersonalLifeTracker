import AppIntents

/// Un LiveActivityIntent a le droit de démarrer une Live Activity sans que l'app soit au premier plan : le raccourci « Démarrer le taf »
/// peut donc l'afficher tout de suite. Si iOS refuse quand même, elle part à la prochaine ouverture de l'app.
extension StartWorkIntent: LiveActivityIntent {}

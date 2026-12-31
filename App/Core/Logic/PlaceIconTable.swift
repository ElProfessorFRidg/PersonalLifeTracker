import Foundation

/// Tous les pictogrammes de lieux, avec les mots et les enseignes qui les font choisir tout seuls. Un mot de plus se rajoute ici.
extension PlaceIcons {
    static let all: [PlaceIcon] = sport + outings + transport + errands + services + outdoors + life

    private static let sport: [PlaceIcon] = [
        PlaceIcon("equitation", "Équitation", .sport, "équestre,équitation,poney,poneys,poney club,haras,écurie,écuries,cheval,chevaux,horse ball,manège,hippique,hippodrome"),
        PlaceIcon("muscu", "Salle de sport", .sport, "salle de sport,muscu,musculation,fitness,gym club,basic fit,fitness park,keepcool,keep cool,orange bleue,neoness,on air,magic form,crossfit,cross training,l appart fitness,gymnase,complexe sportif,salle"),
        PlaceIcon("piscine", "Piscine", .sport, "piscine,natation,centre aquatique,aquatique,aquaboulevard,nautique,water polo"),
        PlaceIcon("foot", "Foot", .sport, "foot,football,futsal,urban soccer,soccer,le five,foot en salle,city stade,fc"),
        PlaceIcon("basket", "Basket", .sport, "basket,basketball,basket ball,playground"),
        PlaceIcon("tennis", "Tennis, padel", .sport, "tennis,padel,squash,roland garros"),
        PlaceIcon("badminton", "Badminton", .sport, "badminton,bad"),
        PlaceIcon("pingpong", "Ping-pong", .sport, "ping pong,tennis de table"),
        PlaceIcon("volley", "Volley", .sport, "volley,volleyball,volley ball,beach volley"),
        PlaceIcon("hand", "Handball", .sport, "hand,handball,hand ball"),
        PlaceIcon("rugby", "Rugby", .sport, "rugby"),
        PlaceIcon("hockey", "Hockey", .sport, "hockey"),
        PlaceIcon("golf", "Golf", .sport, "golf,minigolf,mini golf"),
        PlaceIcon("boxe", "Boxe", .sport, "boxe,boxing,kick boxing,muay thai,mma"),
        PlaceIcon("arts_martiaux", "Arts martiaux", .sport, "arts martiaux,dojo,judo,karaté,taekwondo,aïkido,jujitsu,jiu jitsu,jjb,kung fu,lutte,escrime"),
        PlaceIcon("course", "Course à pied", .sport, "running,course à pied,footing,jogging"),
        PlaceIcon("athletisme", "Stade", .sport, "athlétisme,piste d athlétisme,stade"),
        PlaceIcon("velo", "Vélo", .sport, "vélo,vélos,vélodrome,cyclisme,bmx,vtt,vélib,cycles"),
        PlaceIcon("ski", "Ski", .sport, "ski,snowboard,station de ski,snow"),
        PlaceIcon("patinoire", "Patinoire", .sport, "patinoire,patin,patinage"),
        PlaceIcon("skate", "Skatepark", .sport, "skate,skatepark,skate park,roller"),
        PlaceIcon("escalade", "Escalade", .sport, "escalade,climb up,arkose,vertical art,block out,bloc,accrobranche"),
        PlaceIcon("yoga", "Yoga", .sport, "yoga,pilates,méditation"),
        PlaceIcon("danse", "Danse", .sport, "danse,ballet,hip hop,salsa"),
        PlaceIcon("gym", "Gymnastique", .sport, "gymnastique,gym,trampoline,trampoline park,trampo"),
        PlaceIcon("rando", "Randonnée", .sport, "randonnée,rando,sentier"),
        PlaceIcon("voile", "Voile, bateau", .sport, "voile,club nautique,base nautique,kayak,canoë,aviron,marina,port de plaisance"),
        PlaceIcon("surf", "Surf", .sport, "surf,kitesurf,windsurf,wakeboard,paddle"),
        PlaceIcon("peche", "Pêche", .sport, "pêche,étang de pêche"),
        PlaceIcon("petanque", "Pétanque", .sport, "pétanque,boulodrome,boules"),
        PlaceIcon("karting", "Karting", .sport, "karting,kart,circuit"),
        PlaceIcon("tir", "Tir", .sport, "tir,stand de tir,tir à l arc,paintball,laser game,airsoft")
    ]

    private static let outings: [PlaceIcon] = [
        PlaceIcon("bar", "Bar", .boire, "bar,pub,brasserie,bières,taverne,beer,v and b,estaminet,bistrot,au bureau"),
        PlaceIcon("cocktail", "Cocktails", .boire, "cocktail,cocktails,rooftop,lounge,chicha"),
        PlaceIcon("cave", "Vin", .boire, "cave,cave à vin,vin,vins,vignoble,caviste"),
        PlaceIcon("cafe", "Café", .boire, "café,coffee,starbucks,columbus,salon de thé,thé,bubble tea,torréfacteur,cafétéria"),
        PlaceIcon("restaurant", "Restaurant", .manger, "restaurant,resto,crêperie,buffet,grill,bistro,cantine,flunch,buffalo grill,hippopotamus,courtepaille,del arte,crous,resto u,trattoria,mexicain,indien"),
        PlaceIcon("fastfood", "Fast-food", .manger, "fast food,burger,burgers,mcdo,mcdonald s,mcdonalds,mac do,burger king,kfc,quick,five guys,subway,friterie,frites,snack,big fernand,o tacos,tacos,popeyes,food truck"),
        PlaceIcon("pizza", "Pizzeria", .manger, "pizza,pizzas,pizzeria,domino s,dominos,pizza hut"),
        PlaceIcon("kebab", "Kebab", .manger, "kebab,döner,grec,chawarma,berliner"),
        PlaceIcon("sushi", "Sushi, asiatique", .manger, "sushi,sushis,sushi shop,japonais,chinois,thaï,vietnamien,asiatique,ramen,wok,pho,poke,pokawa,bowl,coréen,noodle"),
        PlaceIcon("glacier", "Glacier", .manger, "glacier,glace,glaces,gelato,amorino"),
        PlaceIcon("boite", "Boîte de nuit", .fete, "boîte,boîte de nuit,discothèque,night club,nightclub,club,macumba"),
        PlaceIcon("fete", "Sortie", .fete, "fête,soirée,anniversaire,salle des fêtes"),
        PlaceIcon("concert", "Concert", .fete, "concert,zénith,festival,accor arena,arena,olympia,opéra,karaoké"),
        PlaceIcon("theatre", "Théâtre", .fete, "théâtre,comedy club,cirque,cabaret,spectacle"),
        PlaceIcon("cinema", "Cinéma", .fete, "cinéma,ciné,ugc,pathé,kinepolis,gaumont,mk2,cgr,megarama"),
        PlaceIcon("bowling", "Bowling", .fete, "bowling"),
        PlaceIcon("billard", "Billard", .fete, "billard,snooker"),
        PlaceIcon("jeux", "Jeux, arcade", .fete, "arcade,escape game,jeux,jeux vidéo,micromania,gaming,vr,réalité virtuelle,lan"),
        PlaceIcon("casino", "Casino", .fete, "casino,poker,pmu"),
        PlaceIcon("parc_attractions", "Parc d'attractions", .fete, "parc d attractions,fête foraine,foire,disneyland,disney,parc astérix,astérix,bagatelle,walibi,puy du fou,futuroscope,aquaparc,parc aquatique"),
        PlaceIcon("musee", "Musée", .fete, "musée,louvre,exposition,expo,galerie"),
        PlaceIcon("musique", "Musique", .fete, "musique,conservatoire,école de musique,répétition,studio,guitare,piano,chorale"),
        PlaceIcon("art", "Atelier, dessin", .fete, "atelier,dessin,peinture,poterie,arts plastiques,beaux arts")
    ]

    private static let transport: [PlaceIcon] = [
        PlaceIcon("gare", "Gare", .transport, "gare,sncf,tgv,train,rer,transilien"),
        PlaceIcon("metro", "Métro", .transport, "métro,station de métro,ratp"),
        PlaceIcon("tram", "Tram", .transport, "tram,tramway"),
        PlaceIcon("bus", "Bus", .transport, "bus,arrêt de bus,gare routière,flixbus,blablacar bus,autocar,arrêt"),
        PlaceIcon("aeroport", "Aéroport", .transport, "aéroport,aérodrome,airport,orly,roissy,terminal,aéroclub"),
        PlaceIcon("ferry", "Ferry, port", .transport, "ferry,embarcadère,gare maritime,croisière,port"),
        PlaceIcon("taxi", "Taxi, VTC", .transport, "taxi,vtc,uber"),
        PlaceIcon("voiture", "Voiture", .transport, "voiture,location de voiture,europcar,hertz,sixt,avis location,concessionnaire,renault,peugeot,citroën,volkswagen,toyota"),
        PlaceIcon("parking", "Parking", .transport, "parking,park relais,parc relais,p r,indigo,effia,q park"),
        PlaceIcon("essence", "Station-service", .transport, "station service,essence,totalenergies,total access,esso,shell,avia,bp"),
        PlaceIcon("recharge", "Borne de recharge", .transport, "borne,borne de recharge,recharge,ionity,supercharger,superchargeur,fastned"),
        PlaceIcon("garage", "Garage", .transport, "garage,contrôle technique,carrosserie,norauto,midas,speedy,feu vert,euromaster,point s,mécanicien,lavage auto"),
        PlaceIcon("moto", "Moto, scooter", .transport, "moto,scooter,dafy moto"),
        PlaceIcon("trottinette", "Trottinette", .transport, "trottinette,lime,dott"),
        PlaceIcon("covoiturage", "Covoiturage", .transport, "covoiturage,aire de covoiturage,blablacar"),
        PlaceIcon("aire", "Autoroute", .transport, "autoroute,péage,aire de repos,aire de service,aire"),
        PlaceIcon("telepherique", "Téléphérique", .transport, "téléphérique,télécabine,télésiège,funiculaire")
    ]

    private static let errands: [PlaceIcon] = [
        PlaceIcon("supermarche", "Supermarché", .achats, "supermarché,hypermarché,supérette,épicerie,courses,carrefour,auchan,leclerc,lidl,aldi,intermarché,monoprix,franprix,super u,hyper u,u express,supermarché match,cora,casino,géant casino,petit casino,naturalia,biocoop,picard,grand frais,costco,drive"),
        PlaceIcon("boulangerie", "Boulangerie", .achats, "boulangerie,pâtisserie,viennoiserie,marie blachère,boulangerie paul,brioche dorée,la mie câline,chocolatier"),
        PlaceIcon("marche", "Marché", .achats, "marché,halles,les halles,primeur,fruits et légumes"),
        PlaceIcon("boucherie", "Boucherie", .achats, "boucherie,charcuterie,boucher,traiteur"),
        PlaceIcon("magasin", "Magasin", .achats, "action,gifi,centrakor,la foir fouille,stokomani,noz,hema,flying tiger,boutique,magasin,bijouterie,friperie"),
        PlaceIcon("centre_commercial", "Centre commercial", .achats, "centre commercial,galerie marchande,westfield,shopping,galeries lafayette,printemps haussmann,outlet,mall"),
        PlaceIcon("vetements", "Vêtements", .achats, "vêtements,zara,h m,kiabi,primark,celio,uniqlo,bershka,pull and bear,c a,gemo,pressing,vinted,mango,levi s"),
        PlaceIcon("chaussures", "Chaussures, sport", .achats, "chaussures,decathlon,intersport,go sport,foot locker,jd sports,courir,nike,adidas,chaussea,eram,besson,cordonnerie"),
        PlaceIcon("bricolage", "Bricolage", .achats, "bricolage,leroy merlin,castorama,brico dépôt,brico,bricomarché,mr bricolage,bricorama,weldom,point p,quincaillerie"),
        PlaceIcon("meubles", "Meubles", .achats, "meubles,ikea,conforama,but,maisons du monde,alinéa,la redoute,emmaüs,literie"),
        PlaceIcon("hightech", "High-tech", .achats, "fnac,darty,boulanger,apple store,ldlc,boutique orange,sfr,bouygues telecom,cash converters,easy cash,téléphone,informatique"),
        PlaceIcon("fleuriste", "Fleuriste, jardin", .achats, "fleuriste,fleurs,jardinerie,jardiland,truffaut,botanic,gamm vert,interflora,monceau fleurs"),
        PlaceIcon("librairie", "Librairie", .achats, "librairie,livres,furet du nord,cultura,gibert,manga,papeterie,maison de la presse"),
        PlaceIcon("cadeau", "Cadeaux, jouets", .achats, "cadeaux,jouets,king jouet,la grande récré,joué club,maxi toys,smyths,lego"),
        PlaceIcon("colis", "Colis", .achats, "colis,mondial relay,relais colis,point relais,chronopost,ups,dhl,colissimo,amazon locker,locker"),
        PlaceIcon("animalerie", "Animalerie", .achats, "animalerie,maxi zoo,tom and co,médor et compagnie,spa refuge"),
        PlaceIcon("laverie", "Laverie", .achats, "laverie,lavomatique,wash"),
        PlaceIcon("tabac", "Tabac", .achats, "tabac,bar tabac,tabac presse,vape,cigarette")
    ]

    private static let services: [PlaceIcon] = [
        PlaceIcon("coiffeur", "Coiffeur", .soins, "coiffeur,coiffure,barbier,barber,barbershop,barber shop,franck provost,jean louis david,tchip,dessange,salon de coiffure"),
        PlaceIcon("beaute", "Beauté, spa", .soins, "beauté,institut,ongles,onglerie,nails,manucure,spa,sauna,hammam,massage,sephora,nocibé,marionnaud,yves rocher,esthétique,épilation,tatouage"),
        PlaceIcon("opticien", "Opticien", .soins, "opticien,optique,optic 2000,afflelou,krys,atol,générale d optique,ophtalmo,ophtalmologue"),
        PlaceIcon("hopital", "Hôpital", .soins, "hôpital,chu,chru,clinique,urgences,maternité,chr,polyclinique,ehpad"),
        PlaceIcon("medecin", "Médecin", .soins, "médecin,docteur,dr,cabinet médical,maison médicale,maison de santé,centre médical,laboratoire,infirmerie,radiologie,psy,psychologue,dermatologue,médecine du travail"),
        PlaceIcon("pharmacie", "Pharmacie", .soins, "pharmacie,parapharmacie"),
        PlaceIcon("dentiste", "Dentiste", .soins, "dentiste,dentaire,orthodontiste"),
        PlaceIcon("kine", "Kiné", .soins, "kiné,kinésithérapeute,ostéo,ostéopathe,rééducation"),
        PlaceIcon("veterinaire", "Vétérinaire", .soins, "vétérinaire,véto"),
        PlaceIcon("poste", "Poste", .service, "poste,la poste,bureau de poste"),
        PlaceIcon("banque", "Banque", .service, "banque,banque postale,crédit agricole,crédit mutuel,bnp,bnp paribas,société générale,lcl,caisse d épargne,cic,banque populaire,distributeur"),
        PlaceIcon("mairie", "Mairie", .service, "mairie,hôtel de ville,préfecture,sous préfecture,caf,cpam,france travail,pôle emploi,mission locale,france services,impôts,centre des impôts,consulat,ambassade"),
        PlaceIcon("police", "Police", .service, "police,commissariat,gendarmerie"),
        PlaceIcon("pompiers", "Pompiers", .service, "pompiers,caserne,sdis"),
        PlaceIcon("tribunal", "Tribunal, avocat", .service, "tribunal,palais de justice,avocat,notaire"),
        PlaceIcon("creche", "Crèche", .service, "crèche,garderie,nounou,assistante maternelle,centre aéré,aire de jeux"),
        PlaceIcon("eglise", "Église", .service, "église,cathédrale,basilique,chapelle,abbaye,paroisse,notre dame"),
        PlaceIcon("mosquee", "Mosquée", .service, "mosquée"),
        PlaceIcon("synagogue", "Synagogue", .service, "synagogue"),
        PlaceIcon("temple", "Temple", .service, "temple,pagode"),
        PlaceIcon("cimetiere", "Cimetière", .service, "cimetière,crématorium,funérarium"),
        PlaceIcon("hotel", "Hôtel", .service, "hôtel,ibis,novotel,mercure,campanile,kyriad,b and b hotel,formule 1,airbnb,gîte,auberge de jeunesse,auberge,chambre d hôtes,première classe"),
        PlaceIcon("associatif", "Association", .service, "association,mjc,croix rouge,resto du cœur,restos du cœur,secours populaire,maison de quartier,centre social,bénévolat,scouts")
    ]

    private static let outdoors: [PlaceIcon] = [
        PlaceIcon("parc", "Parc", .nature, "parc,jardin,square,jardin public,citadelle"),
        PlaceIcon("foret", "Forêt", .nature, "forêt,bois,sous bois"),
        PlaceIcon("plage", "Plage", .nature, "plage,mer,lac,dune,digue,île"),
        PlaceIcon("montagne", "Montagne", .nature, "montagne,mont,col,refuge,sommet"),
        PlaceIcon("camping", "Camping", .nature, "camping,campement,bivouac"),
        PlaceIcon("picnic", "Pique-nique", .nature, "pique nique,barbecue,aire de pique nique"),
        PlaceIcon("zoo", "Zoo", .nature, "zoo,parc animalier,safari,aquarium,nausicaa,pairi daiza,parc zoologique"),
        PlaceIcon("ferme", "Ferme", .nature, "ferme,exploitation agricole,cueillette,maraîcher"),
        PlaceIcon("chateau", "Château, monument", .nature, "château,monument,tour eiffel,fort,ruines,beffroi,arc de triomphe,mémorial"),
        PlaceIcon("photo", "Point de vue", .nature, "point de vue,belvédère,panorama,phare")
    ]

    private static let life: [PlaceIcon] = [
        PlaceIcon("domicile", "Domicile", .maison, "maison,appart,appartement,résidence,immeuble"),
        PlaceIcon("famille", "Famille", .maison, "chez mes parents,mes parents,chez maman,chez papa,mamie,papi,papy,mamy,chez mamie,chez papi,grands parents,chez ma mère,chez mon père,tata,tonton,cousin,cousine,chez ma soeur,chez mon frère"),
        PlaceIcon("amis", "Chez des amis", .maison, "pote,potes,copain,copine,ami,amie,amis,coloc,chez"),
        PlaceIcon("cours", "Cours", .etudes, "lycée,collège,école,université,fac,iut,bts,campus,cfa,centre de formation,amphi"),
        PlaceIcon("bibliotheque", "Bibliothèque", .etudes, "bibliothèque,médiathèque,bu,cdi,learning center"),
        PlaceIcon("examen", "Examen", .etudes, "examen,centre d examen,concours"),
        PlaceIcon("auto_ecole", "Auto-école", .etudes, "auto école,permis,conduite,ecf,ornikar,code de la route"),
        PlaceIcon("taf", "Taf", .taf),
        PlaceIcon("bureau", "Bureau", .taf, "bureau,bureaux,coworking,siège,agence,open space,wojo"),
        PlaceIcon("usine", "Usine", .taf, "usine,fabrique,manufacture"),
        PlaceIcon("entrepot", "Entrepôt", .taf, "entrepôt,plateforme logistique,logistique,dépôt,amazon"),
        PlaceIcon("chantier", "Chantier", .taf, "chantier,btp,travaux"),
        PlaceIcon("lieu", "Autre", .autre)
    ]
}

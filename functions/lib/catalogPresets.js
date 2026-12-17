"use strict";
/**
 * Canonical seed catalog for Wait 2 + Playground presets.
 * Used by seedCatalogPresets and as documentation for Firebase Console uploads.
 * Runtime generation resolves live Firestore docs — not this map.
 */
Object.defineProperty(exports, "__esModule", { value: true });
exports.PLAYGROUND_PRESET_SEEDS = exports.WAIT2_PRESET_SEEDS = void 0;
const MEDIA = "https://media.base44.com/images/public/6a789d07ec305ded14034c10";
const FILES = "https://base44.app/api/apps/6a789d07ec305ded14034c10/files/mp/public/6a789d07ec305ded14034c10";
exports.WAIT2_PRESET_SEEDS = [
    {
        id: "defiant-boxer",
        title: "DEFIANT BOXER",
        subtitle: "Sweaty, brutal, and winning the fight.",
        category: "ACTION",
        place: "a professional boxing ring",
        note: "The person in the reference image is winning a professional boxing fight against another boxer. Sweaty, brutal, but winning. Photorealistic. Cinematic cuts, and the face stays visible. Cinematic music.",
        mediaType: "image",
        sourceImageUrl: `${MEDIA}/b9ac945df_generated_image.png`,
        sortOrder: 1,
    },
    {
        id: "puppy-attack",
        title: "PUPPY ATTACK",
        subtitle: "Eight puppies, one picnic, no escape.",
        category: "COMEDY",
        place: "a picnic field",
        note: "The person in the reference image is lying down in a field as if having a picnic, cutely swarmed by eight cute puppies licking that face. Photorealistic. Cinematic cuts, and the face stays visible. Realistic sound effects.",
        mediaType: "image",
        sourceImageUrl: `${MEDIA}/8a59b52bb_generated_image.png`,
        sortOrder: 2,
    },
    {
        id: "flamengo-dancer",
        title: "FLAMENCO DANCER",
        subtitle: "Twists, drums, and a ballroom that cannot look away.",
        category: "DANCE",
        place: "a crowded ballroom",
        note: "The person in the reference image is an extravagant flamenco dancer. Dance twirls excite the ballroom crowd. The flamenco moves are so surprising that the crowd cannot believe what the person in the reference image is doing. Use a wardrobe outfit appropriate and accurate to the gender shown in the reference image. Photorealistic. Cinematic cuts, and the face stays visible. Realistic sound effects.",
        mediaType: "image",
        sourceImageUrl: `${FILES}/4038b7070_flamengo-carnival-dancer.png`,
        sortOrder: 3,
    },
    {
        id: "superhero-we-need",
        title: "SUPERHERO WE NEED",
        subtitle: "A rain-soaked alley, then the mask comes off.",
        category: "ACTION",
        place: "a rain-soaked city alley at night",
        note: "Use the reference image as the identity and facial reference for an entirely original masked superhero character. The character wears a distinctive, custom-designed tactical superhero suit and mask, with no resemblance to any existing comic-book character or franchise. Scene: a cinematic, rain-soaked urban alley at night, surrounded by towering brick buildings, atmospheric fog, dramatic shadows, and moody blue-gray lighting. The superhero stands confidently in the aftermath of an intense confrontation. Three costumed adversaries wearing dark prison-inspired outfits and simple eye coverings are scattered around the alley, visibly defeated. Suddenly, a fourth adversary approaches from behind. The superhero reacts instantly, executing a powerful, expertly choreographed spinning kick that sends the approaching figure stumbling backward and falling onto the pavement. The superhero pauses, turns toward the camera, and slowly removes the mask with a smirk. The reveal unmistakably shows the face of the person in the original reference image. Visual direction: high-end Hollywood superhero cinematography. Dynamic camera movement, dramatic close-ups, wide establishing shots, fast-paced action editing, impactful slow motion, realistic physical movement, cinematic lighting, atmospheric depth, and sophisticated color grading. Dark, gritty, mysterious urban-superhero atmosphere. Photorealistic, dramatic, and visually spectacular. Entirely original character design.",
        mediaType: "image",
        sourceImageUrl: `${MEDIA}/5385cb0df_generated_image.png`,
        sortOrder: 4,
    },
];
exports.PLAYGROUND_PRESET_SEEDS = [
    {
        id: "moon_landing",
        title: "MOON LANDING",
        description: "One giant leap for the two of you.",
        place: "the surface of the Moon",
        note: "Both of them are in space suits and they landed on the Moon. They look at each other in wonderment that they are here, then back out to the Moon. Soft epic music. Photorealistic.",
        mediaType: "image",
        sourceImageUrl: `${MEDIA}/5f1484104_generated_image.png`,
        sortOrder: 1,
    },
    {
        id: "rollercoaster",
        title: "ROLLERCOASTER",
        description: "You two take the ride of your lives.",
        place: "a theme-park rollercoaster",
        note: "Both of them are seated next to each other as they comically scream on a rollercoaster descending. Realistic, no music, just real rollercoaster sound ambience.",
        mediaType: "image",
        sourceImageUrl: `${MEDIA}/c54bd8fb3_generated_image.png`,
        sortOrder: 2,
    },
    {
        id: "bank_robbery",
        title: "BANK ROBBERY",
        description: "You and your partner pull off a daring heist and make your getaway.",
        place: "outside a bank during a getaway",
        note: "Both of them are running from a bank in an attempted bank robbery. Money is flying out of the bags used for the robbery. Comical but intense as they manically laugh running from the cops while attempting to get away with the robbery. Cinematic cuts, real sound effects, and photorealistic.",
        mediaType: "image",
        sourceImageUrl: `${MEDIA}/9abda915e_generated_image.png`,
        sortOrder: 3,
    },
    {
        id: "skydiving",
        title: "SKYDIVING",
        description: "Jump out of a plane together.",
        place: "freefall high above the earth",
        note: "Both of them are skydiving out of a military plane, yelling in excitement as they soar toward the land from the high sky. Cinematic cuts, real sound effects, and photorealistic.",
        mediaType: "image",
        sourceImageUrl: `${MEDIA}/185ed8143_generated_image.png`,
        sortOrder: 4,
    },
    {
        id: "dinosaur_attack",
        title: "DINOSAUR ATTACK",
        description: "You're running for your lives!",
        place: "a prehistoric landscape",
        note: "Both of them are running from a dinosaur attack in a dinosaur land, yelling in excitement, fear, and laughter during a wild dinosaur adventure while escaping the danger as the gargantuan dinosaur is behind them. Cinematic cuts, real sound effects, and no comical sound effects. Photorealistic.",
        mediaType: "image",
        sourceImageUrl: `${MEDIA}/6024428b8945baf319e985064da0c054_generated_image.png`,
        sortOrder: 5,
    },
];
//# sourceMappingURL=catalogPresets.js.map